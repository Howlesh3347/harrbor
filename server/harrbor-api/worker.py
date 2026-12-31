"""The photos worker: it runs beside Harrbor's server and does what Automation in
Photos shows. It upscales with Gigapixel on the PC, reduces, and takes pictures
from the phone, the browser and links. Its own code is in another repository.

It reaches pictures only through the routes here, with a token made here.
"""

from __future__ import annotations

import hmac
import os
import re
import secrets
import tempfile
import threading
import time
from collections.abc import Callable
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import httpx
from fastapi import APIRouter, Depends, Header, HTTPException, Request, Response
from fastapi.responses import StreamingResponse
from pydantic import BaseModel, Field
from starlette.concurrency import run_in_threadpool

from photos import Library

URL = "http://harrbor-photos-worker:8765"
NOT_RUNNING = "Automation is not running on your server."
MAX_FROM_BROWSER = 200 * 1024 * 1024


class Worker:
    def __init__(self, url: str = URL, transport: httpx.BaseTransport | None = None) -> None:
        self._http = httpx.Client(base_url=url, transport=transport, timeout=httpx.Timeout(60.0, connect=3.0))

    def ask(self, method: str, path: str, **more: Any) -> httpx.Response:
        try:
            answer = self._http.request(method, path, **more)
        except httpx.HTTPError:
            raise HTTPException(status_code=503, detail=NOT_RUNNING)
        if answer.status_code >= 400:
            try:
                why = str(answer.json()["error"]).strip()
            except (ValueError, KeyError, TypeError):
                why = ""
            why = why[:1].upper() + why[1:] + ("" if why.endswith(".") else ".") if why else "That did not work."
            raise HTTPException(status_code=answer.status_code if answer.status_code in (400, 404) else 502, detail=why)
        return answer

    def order(self, pictures: list[dict[str, str]], mode: str, album: dict[str, str] | None = None, drop_original: bool = False) -> int:
        """Starts work. How many; one that is on its way already is left alone."""
        return self.ask("POST", "/api/orders", json={
            "pictures": pictures, "mode": mode, "album": album, "drop_original": drop_original}).json()["taken"]

    def state(self, picture: str) -> str:
        """"waiting", "finished", "failed" or nothing."""
        return self.ask("GET", f"/api/pictures/{picture}", timeout=5.0).json()["state"]


@dataclass(frozen=True)
class WorkerConfig:
    library: Library
    token_file: Path
    worker_url: str = URL
    transport: httpx.AsyncBaseTransport | None = None


class These(BaseModel):
    pictures: list[str] = Field(min_length=1, max_length=1000)
    on: bool = True


def token_of(file: Path) -> str:
    """Made once. The worker reads the same file."""
    try:
        return file.read_text(encoding="utf-8").strip()
    except OSError:
        file.parent.mkdir(parents=True, exist_ok=True)
        token = secrets.token_hex(32)
        fd = os.open(file, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(token)
        return token


def create_worker_router(config: WorkerConfig) -> APIRouter:
    library, token = config.library, token_of(config.token_file)

    def is_worker(x_worker_token: str = Header(default="")) -> None:
        if not hmac.compare_digest(x_worker_token.encode(), token.encode()):
            raise HTTPException(status_code=401, detail="Not for you.")

    router = APIRouter()
    mine = APIRouter(prefix="/api/v1/worker", dependencies=[Depends(is_worker)])

    @mine.get("/albums")
    def albums() -> dict[str, Any]:
        return {"albums": [{"id": a["id"], "name": a["name"]} for a in library.albums()]}

    @mine.post("/albums/{album}")
    def put_in_album(album: str, asked: These) -> dict[str, bool]:
        library.put_in_album(album, asked.pictures, asked.on)
        return {"done": True}

    @mine.put("/pictures")
    async def add(request: Request, name: str, like: str | None = None) -> dict[str, Any]:
        """A new picture. `like`: with the date of that one."""
        fd, path = tempfile.mkstemp(prefix="from-worker-")
        try:
            with os.fdopen(fd, "wb") as f:
                async for part in request.stream():
                    f.write(part)
            picture, new = await run_in_threadpool(library.add, Path(path), name[:200], time.time(), like)
        finally:
            os.unlink(path)
        return {"id": picture, "new": new}

    @mine.get("/pictures/{picture}")
    def there(picture: str) -> dict[str, bool]:
        return {"there": library.there(picture)}

    @mine.get("/pictures/{picture}/file")
    def file(picture: str) -> StreamingResponse:
        status, told, body = library.original(picture, None)
        return StreamingResponse(body, status_code=status, headers=told)

    @mine.get("/pictures/{picture}/small")
    def small(picture: str) -> Response:
        data, kind = library.small(picture)
        return Response(data, media_type=kind)

    @mine.post("/pictures/{picture}/albums")
    def copy_albums(picture: str, asked: These) -> dict[str, bool]:
        for other in asked.pictures:
            library.copy_albums(picture, other)
        return {"done": True}

    @mine.post("/stacks")
    def stack(asked: These) -> dict[str, bool]:
        library.stack(asked.pictures, asked.pictures[0])
        return {"done": True}

    @mine.post("/trash")
    def trash(asked: These) -> dict[str, bool]:
        library.trash(asked.pictures, False)
        return {"done": True}

    router.include_router(mine)

    # The browser extension has no Harrbor sign-in: the worker checks its token.
    browser = httpx.AsyncClient(base_url=config.worker_url, transport=config.transport, timeout=httpx.Timeout(120.0, connect=3.0))

    @router.api_route("/api/ext/{path:path}", methods=["GET", "POST"])
    async def extension(request: Request, path: str) -> Response:
        given = request.headers.get("x-harrbor-token") or request.headers.get("x-foto-scale-token") or ""
        if not re.fullmatch(r"(ping|albums|capture|jobs|jobs/\d+/thumb)", path) or not given:
            raise HTTPException(status_code=404 if given else 401, detail="Not for you.")
        if int(request.headers.get("content-length") or 0) > MAX_FROM_BROWSER:
            raise HTTPException(status_code=413, detail="Pictures from the browser can have up to 200 MB.")
        # The token first, before a large picture is taken.
        try:
            if request.method == "POST" and (await browser.get("/api/ext/ping", headers={"x-harrbor-token": given})).status_code != 200:
                return Response('{"error": "wrong or missing token"}', status_code=401, media_type="application/json")
            headers = {"x-harrbor-token": given, **{h: request.headers[h] for h in ("content-type", "content-length") if h in request.headers}}
            answer = await browser.request(request.method, f"/api/ext/{path}", params=request.query_params, headers=headers,
                                           content=request.stream() if request.method == "POST" else None)
        except httpx.HTTPError:
            raise HTTPException(status_code=503, detail=NOT_RUNNING)
        return Response(answer.content, status_code=answer.status_code, media_type=answer.headers.get("content-type"),
                        headers={"Cache-Control": "no-store"})

    return router


def repeat(every: float, work: Callable[[], Any], name: str) -> None:
    """In the background, for as long as the server runs."""

    def run() -> None:
        while True:
            time.sleep(every)
            try:
                work()
            except (HTTPException, httpx.HTTPError, OSError, KeyError, ValueError):
                pass  # restarting, or not connected

    threading.Thread(target=run, name=name, daemon=True).start()
