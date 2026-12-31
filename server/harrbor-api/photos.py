"""Pictures for Harrbor's Photos.

The app only knows pictures, albums and stacks. Where they are kept is up to one
class with the methods of `Library`: Harrbor's own (own_library.py) or Immich.
"""

from __future__ import annotations

import base64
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
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass
from datetime import UTC, datetime, timedelta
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
# The first part of the tags that started the work in Immich once.
OLD_WORK_TAGS = "Foto Scale"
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


def _seconds(moment: str, hours: float) -> int:
    at = datetime.fromisoformat(moment.replace("Z", "+00:00")) + timedelta(hours=hours)
    return int(at.timestamp())


class ImmichLibrary:
    def __init__(
        self, *, url: str, sign_in: Callable[[], str], session_file: Path, transport: httpx.BaseTransport | None = None
    ) -> None:
        self._http = httpx.Client(
            base_url=url, transport=transport, timeout=httpx.Timeout(60.0, connect=4.0),
            limits=httpx.Limits(max_connections=40, max_keepalive_connections=20),
        )
        self._sign_in = sign_in
        self._file = session_file
        self._guard = threading.Lock()
        self._token: str | None = None

    def _session(self, refused: str | None = None) -> str:
        with self._guard:
            if self._token is None:
                try:
                    self._token = self._file.read_text(encoding="utf-8").strip()
                except OSError:
                    self._token = ""
            if not self._token or self._token == refused:
                self._token = self._sign_in()
                fd = os.open(self._file, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
                with os.fdopen(fd, "w", encoding="utf-8") as f:
                    f.write(self._token)
            return self._token

    def _send(self, method: str, path: str, *, stream: bool = False, headers: dict[str, str] | None = None, **more: Any) -> httpx.Response:
        token = self._session()
        for last in (False, True):
            request = self._http.build_request(
                method, f"/api{path}", headers={"Authorization": f"Bearer {token}", **(headers or {})}, **more)
            try:
                answer = self._http.send(request, stream=stream)
            except httpx.HTTPError:
                raise HTTPException(status_code=503, detail="Your pictures are not reachable right now. Try again in a minute.")
            if answer.status_code == 401 and not last:
                answer.close()
                token = self._session(refused=token)
                continue
            break
        if answer.status_code >= 400:
            answer.close()
            missing = answer.status_code in (400, 404)
            raise HTTPException(status_code=404 if missing else 502, detail="This picture is not there any more." if missing else "The library answered with an error.")
        return answer

    def pictures(self, album: str | None) -> list[list[Any]]:
        if album == TRASH:
            which = {"isTrashed": "true", "order": "desc"}
        elif album == FAVOURITES:
            which = {"isFavorite": "true", "withStacked": "true", "order": "desc"}
        else:
            which = {"albumId": album} if album else {"visibility": "timeline"}
            which |= {"withStacked": "true", "order": "desc"}
        months = [b["timeBucket"] for b in self._send("GET", "/timeline/buckets", params=which).json()]

        def month(start: str) -> list[list[Any]]:
            b = self._send("GET", "/timeline/bucket", params={**which, "timeBucket": start}).json()
            stacks = b.get("stack") or [None] * len(b["id"])
            lengths = b.get("duration") or [0] * len(b["id"])
            return [
                [
                    b["id"][n], round(b["ratio"][n] or 1, 4), _seconds(b["fileCreatedAt"][n], b["localOffsetHours"][n] or 0),
                    0 if b["isImage"][n] else 1, int(stacks[n][1]) if stacks[n] else 1, bool(b["isFavorite"][n]),
                    hashlib.sha1((b["thumbhash"][n] or "").encode()).hexdigest()[:8],
                    round((lengths[n] or 0) / 1000),
                ]
                for n in range(len(b["id"]))
            ]

        with ThreadPoolExecutor(6) as together:
            return [picture for part in together.map(month, months) for picture in part]

    def albums(self) -> list[dict[str, Any]]:
        return [
            {"id": a["id"], "name": a["albumName"], "count": a["assetCount"], "cover": a.get("albumThumbnailAssetId") or ""}
            for a in self._send("GET", "/albums").json()
        ]

    @staticmethod
    def _described(a: dict[str, Any]) -> dict[str, Any]:
        exif = a.get("exifInfo") or {}
        return {
            "id": a["id"], "name": a["originalFileName"], "video": a["type"] == "VIDEO",
            "width": a.get("width") or exif.get("exifImageWidth") or 0,
            "height": a.get("height") or exif.get("exifImageHeight") or 0,
            "bytes": exif.get("fileSizeInByte") or 0,
            "version": hashlib.sha1((a.get("thumbhash") or "").encode()).hexdigest()[:8],
        }

    def picture(self, picture: str) -> dict[str, Any]:
        a = self._send("GET", f"/assets/{picture}").json()
        exif = a.get("exifInfo") or {}
        inside = [x["albumName"] for x in self._send("GET", "/albums", params={"assetId": picture}).json()]
        stack = []
        if a.get("stack"):
            whole = self._send("GET", f"/stacks/{a['stack']['id']}").json()
            stack = [self._described(x) for x in whole["assets"]]
            stack.sort(key=lambda x: x["id"] != whole["primaryAssetId"])
        tags = [t["value"] for t in a.get("tags") or []]
        camera = " ".join(x for x in (exif.get("make"), exif.get("model")) if x)
        return {
            **self._described(a), "when": _seconds(a["localDateTime"], 0), "camera": camera, "about": exif.get("description") or "",
            "favourite": bool(a.get("isFavorite")), "tags": [t for t in tags if t.split("/")[0] != OLD_WORK_TAGS],
            "place": ", ".join(x for x in (exif.get("city"), exif.get("country")) if x), "albums": inside, "stack": stack,
        }

    def _image(self, picture: str, size: str) -> tuple[bytes, str]:
        answer = self._send("GET", f"/assets/{picture}/thumbnail", params={"size": size})
        return answer.content, answer.headers.get("content-type", "image/jpeg")

    def small(self, picture: str) -> tuple[bytes, str]:
        return self._image(picture, "thumbnail")

    def screen(self, picture: str) -> tuple[bytes, str]:
        return self._image(picture, "preview")

    def original(self, picture: str, part: str | None) -> tuple[int, dict[str, str], Iterator[bytes]]:
        return self._file_of(f"/assets/{picture}/original", part)

    def playback(self, video: str, part: str | None) -> tuple[int, dict[str, str], Iterator[bytes]]:
        return self._file_of(f"/assets/{video}/video/playback", part)

    def _file_of(self, path: str, part: str | None) -> tuple[int, dict[str, str], Iterator[bytes]]:
        answer = self._send("GET", path, stream=True, headers={"Accept-Encoding": "identity", **({"Range": part} if part else {})})

        def body() -> Iterator[bytes]:
            try:
                yield from answer.iter_bytes(256 * 1024)
            finally:
                answer.close()

        told = {n: answer.headers[n] for n in ("content-type", "content-length", "content-range", "accept-ranges") if n in answer.headers}
        return answer.status_code, told, body()

    def texts(self) -> dict[str, str]:
        top, found = {}, {}
        for stack in self._send("GET", "/stacks").json():
            for a in stack["assets"]:
                top[a["id"]] = stack["primaryAssetId"]

        def note(picture: str, *words: Any) -> None:
            found.setdefault(top.get(picture, picture), []).extend(str(w) for w in words if w)

        page: int | None = 1
        while page:
            part = self._send("POST", "/search/metadata", json={"withExif": True, "size": 1000, "page": page}).json()["assets"]
            for a in part["items"]:
                exif = a.get("exifInfo") or {}
                note(a["id"], a["originalFileName"], *(exif.get(k) for k in ("description", "make", "model", "lensModel", "city", "state", "country")))
            page = int(part["nextPage"]) if part.get("nextPage") else None
        for album in self.albums():
            for row in self.pictures(album["id"]):
                note(row[0], album["name"])
        for tag in self._send("GET", "/tags").json():
            if not tag["value"].startswith(OLD_WORK_TAGS):
                answer = self._send("POST", "/search/metadata", json={"tagIds": [tag["id"]], "size": 1000}).json()
                for a in answer["assets"]["items"]:
                    note(a["id"], tag["value"])
        return {picture: "\n".join(words) for picture, words in found.items()}

    # Changes.

    def add(self, file: Path, name: str, modified: float, like: str | None = None) -> tuple[str, bool]:
        when = self._send("GET", f"/assets/{like}").json()["fileCreatedAt"] if like else datetime.fromtimestamp(modified, UTC).strftime("%Y-%m-%dT%H:%M:%S.000Z")
        with file.open("rb") as f:
            answer = self._send("POST", "/assets", files={"assetData": (name, f, "application/octet-stream")},
                                data={"fileCreatedAt": when, "fileModifiedAt": when}, timeout=900.0).json()
        known = answer.get("status") == "duplicate"
        if known and self._send("GET", f"/assets/{answer['id']}").json().get("isTrashed"):
            self.restore([answer["id"]], [])
        return answer["id"], not known

    def versions(self, pictures: list[str]) -> list[list[dict[str, Any]]]:
        return [versions for _, versions in self._each(self._versions, pictures)]

    def there(self, picture: str) -> bool:
        try:
            return not self._send("GET", f"/assets/{picture}").json().get("isTrashed")
        except HTTPException as error:
            if error.status_code == 404:
                return False
            raise

    def copy_albums(self, source: str, target: str) -> None:
        self._send("PUT", "/assets/copy", json={"sourceId": source, "targetId": target, "albums": True, "sharedLinks": False,
                                                "stack": False, "favorite": False, "sidecar": False})

    def _each(self, work: Callable[[str], Any], pictures: list[str]) -> list[Any]:
        with ThreadPoolExecutor(6) as together:
            return list(together.map(work, pictures))

    def _versions(self, picture: str) -> tuple[str, list[dict[str, Any]]]:
        """Its stack, or "", and all versions with the one on top first."""
        a = self._send("GET", f"/assets/{picture}").json()
        if not a.get("stack"):
            return "", [self._described(a)]
        whole = self._send("GET", f"/stacks/{a['stack']['id']}").json()
        versions = [self._described(x) for x in whole["assets"]]
        versions.sort(key=lambda x: x["id"] != whole["primaryAssetId"])
        return whole["id"], versions or [self._described(a)]

    def _whole(self, pictures: list[str]) -> list[str]:
        found = [v["id"] for _, versions in self._each(self._versions, pictures) for v in versions]
        return list(dict.fromkeys(pictures + found))

    def trash(self, pictures: list[str], whole: bool) -> dict[str, Any]:
        stacks: dict[str, list[str]] = {}
        going = list(dict.fromkeys(pictures))
        for stack, versions in self._each(self._versions, going):
            if stack:
                stacks[stack] = [v["id"] for v in versions]
        if whole:
            going = list(dict.fromkeys(going + [v for versions in stacks.values() for v in versions]))
        changed = []
        for stack, versions in stacks.items():
            left = [v for v in versions if v not in going]
            if not left:
                continue  # all of it goes, and comes back as it is
            changed.append(versions)
            # What stays must not hang on something in the trash: it would not be shown.
            if len(left) == 1:
                self._send("DELETE", f"/stacks/{stack}")
            elif versions[0] in going:
                self._send("PUT", f"/stacks/{stack}", json={"primaryAssetId": left[0]})
        self._send("DELETE", "/assets", json={"ids": going, "force": False})
        return {"pictures": going, "stacks": changed}

    def restore(self, pictures: list[str], stacks: list[list[str]]) -> None:
        self._send("POST", "/trash/restore/assets", json={"ids": pictures})
        for versions in stacks:
            self._send("POST", "/stacks", json={"assetIds": versions})
        # One version of a stack whose first is still in the trash.
        for picture in pictures:
            a = self._send("GET", f"/assets/{picture}").json()
            if a.get("stack"):
                here = [x["id"] for x in self._send("GET", f"/stacks/{a['stack']['id']}").json()["assets"]]
                if a["stack"]["primaryAssetId"] not in here:
                    self._send("PUT", f"/stacks/{a['stack']['id']}", json={"primaryAssetId": picture})

    def delete(self, pictures: list[str]) -> int:
        trashed = {p[0] for p in self.pictures(TRASH)}
        going = [p for p in pictures if p in trashed]
        if going:
            self._send("DELETE", "/assets", json={"ids": going, "force": True})
        return len(going)

    def favourite(self, pictures: list[str], on: bool) -> None:
        self._send("PUT", "/assets", json={"ids": pictures, "isFavorite": on})

    def add_album(self, name: str, pictures: list[str]) -> str:
        return self._send("POST", "/albums", json={"albumName": name, "assetIds": self._whole(pictures)}).json()["id"]

    def rename_album(self, album: str, name: str) -> None:
        self._send("PATCH", f"/albums/{album}", json={"albumName": name})

    def delete_album(self, album: str) -> None:
        self._send("DELETE", f"/albums/{album}")

    def put_in_album(self, album: str, pictures: list[str], inside: bool) -> None:
        self._send("PUT" if inside else "DELETE", f"/albums/{album}/assets", json={"ids": self._whole(pictures)})

    def stack(self, pictures: list[str], top: str | None = None) -> str:
        found = {v["id"]: v for _, versions in self._each(self._versions, pictures) for v in versions}
        order = sorted(found.values(), key=lambda v: (v["id"] != top, -(v["width"] * v["height"])))
        if len(order) < 2:
            raise HTTPException(status_code=400, detail="A stack needs two pictures.")
        self._send("POST", "/stacks", json={"assetIds": [v["id"] for v in order]})
        return order[0]["id"]

    def unstack(self, picture: str, only: bool) -> None:
        stack, versions = self._versions(picture)
        if not stack:
            return
        if not only or len(versions) <= 2:
            self._send("DELETE", f"/stacks/{stack}")
            return
        if versions[0]["id"] == picture:
            self._send("PUT", f"/stacks/{stack}", json={"primaryAssetId": versions[1]["id"]})
        self._send("DELETE", f"/stacks/{stack}/assets/{picture}")

    def put_on_top(self, picture: str) -> None:
        stack, _ = self._versions(picture)
        if stack:
            self._send("PUT", f"/stacks/{stack}", json={"primaryAssetId": picture})

    # For library_copy.py.

    def everything(self) -> Iterator[dict[str, Any]]:
        """Every picture and version, in the words of own_library.py, and those in the trash."""
        places = {}
        for stack in self._send("GET", "/stacks").json():
            whole = sorted(stack["assets"], key=lambda a: (a["id"] != stack["primaryAssetId"], -(a.get("width") or 0) * (a.get("height") or 0), a["id"]))
            places |= {a["id"]: (stack["id"], n) for n, a in enumerate(whole)}
        rows = {r[0]: r for album in (None, TRASH) for r in self.pictures(album)}
        page: int | None = 1
        seen = set()
        while page:
            part = self._send("POST", "/search/metadata", json={
                "withExif": True, "withDeleted": True, "withStacked": True, "size": 1000, "page": page}).json()["assets"]
            for a in part["items"]:
                if a["id"] in seen or a.get("visibility") == "hidden":  # the moving part of a live photo
                    continue
                seen.add(a["id"])
                exif, told = a.get("exifInfo") or {}, self._described(a)
                stack, position = places.get(a["id"], (None, 0))
                row = rows.get(a["id"])
                yield {
                    "id": a["id"], "name": told["name"], "sha1": base64.b64decode(a["checksum"]).hex(), "bytes": told["bytes"],
                    "width": told["width"], "height": told["height"], "video": int(told["video"]),
                    "seconds": row[7] if row else _length(a.get("duration")),
                    "taken": row[2] if row else _seconds(a["localDateTime"], 0), "added": _seconds(a.get("createdAt") or a["fileCreatedAt"], 0),
                    "camera": " ".join(x for x in (exif.get("make"), exif.get("model")) if x), "lens": exif.get("lensModel") or "",
                    "about": exif.get("description") or "", "place": ", ".join(x for x in (exif.get("city"), exif.get("country")) if x),
                    "favourite": int(bool(a.get("isFavorite"))), "trashed": time.time() if a.get("isTrashed") else None,
                    "stack": stack, "position": position, "version": told["version"],
                }
            page = int(part["nextPage"]) if part.get("nextPage") else None

    def _found(self, **which: Any) -> Iterator[str]:
        page: int | None = 1
        while page:
            part = self._send("POST", "/search/metadata", json={**which, "withStacked": True, "size": 1000, "page": page}).json()["assets"]
            yield from (a["id"] for a in part["items"])
            page = int(part["nextPage"]) if part.get("nextPage") else None

    def albums_whole(self) -> list[dict[str, Any]]:
        return [{"id": a["id"], "name": a["albumName"], "made": _seconds(a["createdAt"], 0), "pictures": list(self._found(albumIds=[a["id"]], withDeleted=True))}
                for a in self._send("GET", "/albums").json()]

    def tags_whole(self) -> dict[str, list[str]]:
        found: dict[str, list[str]] = {}
        for tag in self._send("GET", "/tags").json():
            if not tag["value"].startswith(OLD_WORK_TAGS):
                for picture in self._found(tagIds=[tag["id"]], withDeleted=True):
                    found.setdefault(picture, []).append(tag["value"])
        return found


def _length(told: Any) -> int:
    """Milliseconds, or "0:00:07.000"."""
    if isinstance(told, str):
        hours, minutes, seconds = (float(x) for x in told.split(":"))
        return round(hours * 3600 + minutes * 60 + seconds)
    return round((told or 0) / 1000)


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
