"""Foto Scale's queue for the PC that has Topaz Gigapixel.

Harrbor on that PC takes a picture, lets Gigapixel upscale it and brings the
result back. Foto Scale itself is only reachable inside the server.
"""

from __future__ import annotations

import os
import shutil
import tempfile
import time
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any, Callable

import httpx
from fastapi import APIRouter, Depends, HTTPException, Request
from fastapi.responses import StreamingResponse
from starlette.concurrency import run_in_threadpool

# A 6x picture without loss can be this large. It comes in pieces, because the
# entrance takes 100 MB at a time.
MAX_BYTES = 2 * 1024**3


@dataclass(frozen=True)
class UpscaleConfig:
    require_auth: Callable[..., Any]
    foto_scale_url: str = "http://foto-scale_harrbor-foto-scale-1:8765"
    transport: httpx.BaseTransport | None = None
    folder: Path = field(default_factory=lambda: Path(tempfile.gettempdir()) / "harrbor-upscaled")


def create_upscale_router(config: UpscaleConfig) -> APIRouter:
    router = APIRouter(prefix="/api/v1/upscale", dependencies=[Depends(config.require_auth)])
    http = httpx.Client(
        base_url=config.foto_scale_url, transport=config.transport, timeout=httpx.Timeout(600.0, connect=3.0)
    )

    def ask(method: str, path: str, **kwargs: Any) -> dict[str, Any]:
        try:
            reply = http.request(method, path, **kwargs)
        except httpx.HTTPError:
            raise HTTPException(status_code=503, detail="Automation is not running on your server.")
        if reply.status_code >= 400:
            try:
                detail = str(reply.json().get("error"))
            except ValueError:
                detail = "Automation on your server needs an update for this."
            raise HTTPException(status_code=reply.status_code, detail=detail)
        return reply.json()

    def part(job: int) -> Path:
        return config.folder / f"{job}.part"

    @router.get("")
    def state() -> dict[str, Any]:
        return ask("GET", "/api/pc")

    @router.post("")
    def problem(payload: dict[str, Any]) -> dict[str, Any]:
        return ask("POST", "/api/pc", json={"problem": str(payload.get("problem") or "")})

    @router.post("/next")
    def take() -> dict[str, Any]:
        return ask("POST", "/api/pc/next")

    @router.post("/{job}")
    def note(job: int, payload: dict[str, Any]) -> dict[str, Any]:
        return ask("POST", f"/api/pc/jobs/{job}", json={k: payload[k] for k in ("note", "failed", "back") if k in payload})

    @router.get("/{job}/picture")
    def picture(job: int) -> StreamingResponse:
        request = http.build_request("GET", f"/api/pc/jobs/{job}/picture")
        try:
            reply = http.send(request, stream=True)
        except httpx.HTTPError:
            raise HTTPException(status_code=503, detail="Automation is not running on your server.")
        if reply.status_code != 200:
            reply.close()
            raise HTTPException(status_code=404, detail="Not one of yours.")

        def pieces():
            try:
                yield from reply.iter_bytes(256 * 1024)
            finally:
                reply.close()

        length = reply.headers.get("content-length")
        return StreamingResponse(pieces(), media_type="application/octet-stream",
                                 headers={"content-length": length} if length else {})

    @router.put("/{job}/result")
    async def result(job: int, request: Request, offset: int, total: int) -> dict[str, Any]:
        """One piece of the finished picture. The last one hands it to Foto Scale."""
        if not 0 < total <= MAX_BYTES:
            raise HTTPException(status_code=413, detail="The picture is too large.")
        config.folder.mkdir(parents=True, exist_ok=True)
        for old in config.folder.iterdir():
            if time.time() - old.stat().st_mtime > 24 * 60 * 60:
                old.unlink(missing_ok=True)
        target = part(job)
        have = target.stat().st_size if target.exists() else 0
        if offset == 0:
            have = 0
        if offset != have:
            # The connection broke: go on from what is here.
            return {"offset": have, "done": False}
        if shutil.disk_usage(config.folder).free < total + 5 * 1024**3:
            raise HTTPException(status_code=507, detail="The server is almost full.")
        with open(target, "wb" if offset == 0 else "ab") as kept:
            async for piece in request.stream():
                have += len(piece)
                if have > total:
                    raise HTTPException(status_code=400, detail="More than was announced.")
                kept.write(piece)
        if have < total:
            return {"offset": have, "done": False}

        def hand_over() -> dict[str, Any]:
            with open(target, "rb") as kept:
                return ask("PUT", f"/api/pc/jobs/{job}/result", content=iter(lambda: kept.read(1024 * 1024), b""),
                           headers={"content-length": str(os.path.getsize(target))})

        try:
            await run_in_threadpool(hand_over)
        finally:
            target.unlink(missing_ok=True)
        return {"offset": have, "done": True}

    return router
