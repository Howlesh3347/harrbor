"""Pictures shared from the phone, handed to Foto Scale.

Foto Scale puts them in Immich, as they are or enlarged first. It has its own
connection to Immich, so Harrbor needs none.
"""

from __future__ import annotations

import re
import tempfile
from dataclasses import dataclass
from typing import Any, Callable

import httpx
from fastapi import APIRouter, Depends, HTTPException, Request
from starlette.concurrency import run_in_threadpool

# Foto Scale's own limit.
MAX_BYTES = 200 * 1024 * 1024
# What Foto Scale offers by itself, before it can say so (0.3).
BEFORE = [
    {"id": "send", "title": "Save", "about": ""},
    {"id": "process", "title": "Upscale", "about": "Saved in Immich when it is done"},
]


@dataclass(frozen=True)
class ShareConfig:
    require_auth: Callable[..., Any]
    log_event: Callable[[str, str, str], None]
    foto_scale_url: str = "http://foto-scale_harrbor-foto-scale-1:8765"
    transport: httpx.BaseTransport | None = None


def create_share_router(config: ShareConfig) -> APIRouter:
    router = APIRouter(prefix="/api/v1", dependencies=[Depends(config.require_auth)])
    http = httpx.Client(
        base_url=config.foto_scale_url, transport=config.transport, timeout=httpx.Timeout(120.0, connect=3.0)
    )

    def ask(path: str) -> dict[str, Any]:
        try:
            reply = http.get(path, timeout=10.0)
            reply.raise_for_status()
            return reply.json()
        except (httpx.HTTPError, ValueError):
            raise HTTPException(status_code=503, detail="Automation is not running on your server.")

    @router.get("/share")
    def targets() -> dict[str, Any]:
        """Whether Foto Scale can take pictures now, and Immich's albums."""
        try:
            if not ask("/api/status").get("immich_ready"):
                return {"ready": False, "problem": "Photos on your server needs a key first.", "albums": []}
            albums = ask("/api/albums")
        except HTTPException as error:
            return {"ready": False, "problem": error.detail, "albums": []}
        direct = None
        try:
            offered = ask("/api/choices")
            choices, direct = offered["share"], offered.get("direct")
        except (HTTPException, KeyError):
            choices = BEFORE
        return {
            "ready": True,
            "problem": "",
            "choices": [{**c, **({"to": "Automation"} if c.get("to") else {})} for c in choices],
            # What the phone does without asking, set in Foto Scale. None: it asks.
            "direct": direct,
            "albums": [{"id": str(a["id"]), "name": str(a["name"])} for a in albums.get("albums") or []],
        }

    @router.post("/share/pictures", status_code=201)
    async def picture(request: Request, name: str, mode: str, album: str = "") -> dict[str, Any]:
        if not re.fullmatch(r"[a-z_]{1,30}", mode):
            raise HTTPException(status_code=400, detail="Unknown choice.")
        name = re.sub(r"[\x00-\x1f/\\]", "_", name).strip()[:200] or "picture"
        size = 0
        # Large pictures wait on disk, not in memory.
        with tempfile.SpooledTemporaryFile(max_size=4 * 1024 * 1024) as kept:
            async for part in request.stream():
                size += len(part)
                if size > MAX_BYTES:
                    raise HTTPException(status_code=413, detail="Pictures from the share menu can have up to 200 MB.")
                kept.write(part)
            if not size:
                raise HTTPException(status_code=400, detail="The picture is empty.")
            kept.seek(0)

            def send() -> httpx.Response:
                return http.post(
                    "/api/upload",
                    data={"mode": mode, "album": album, "filename": name},
                    files={"file": (name, kept, "application/octet-stream")},
                )

            try:
                reply = await run_in_threadpool(send)
            except httpx.HTTPError:
                raise HTTPException(status_code=503, detail="Automation is not running on your server.")
        if reply.status_code == 400:
            raise HTTPException(status_code=400, detail="Automation does not know this choice.")
        if reply.status_code != 201:
            raise HTTPException(status_code=502, detail="This picture was not taken.")
        config.log_event("share", "INFO", f"Picture sent to Foto Scale ({mode}).")
        return {"job": reply.json().get("job")}

    @router.post("/app/opening")
    def opening(payload: dict[str, Any]) -> dict[str, bool]:
        """How smooth the opening animation was, so it can be judged by numbers."""
        numbers = {}
        for key in ("frames", "late", "slowest_ms", "build_ms", "raster_ms", "hz"):
            try:
                numbers[key] = min(max(int(payload[key]), 0), 100_000)
            except (KeyError, TypeError, ValueError):
                raise HTTPException(status_code=400, detail=f"{key} is missing.")
        stops = []
        for stop in (payload.get("stops") or [])[:4]:
            try:
                at, gap, build, draw = (min(max(int(n), 0), 100_000) for n in stop)
            except (TypeError, ValueError):
                raise HTTPException(status_code=400, detail="stops are four numbers each.")
            stops.append(f"{gap} ms at {at} (build {build}, draw {draw})")
        try:
            waited = min(max(int(payload.get("waited_ms") or 0), 0), 100_000)
        except (TypeError, ValueError):
            waited = 0
        device = "phone" if payload.get("device") == "android" else "PC"
        config.log_event(
            "app",
            "INFO",
            f"Opening animation on the {device}: {numbers['frames']} pictures at {numbers['hz']} Hz, {numbers['late']} late, "
            f"slowest {numbers['slowest_ms']} ms (typical build {numbers['build_ms']}, draw {numbers['raster_ms']}), began after {waited} ms. Longest stops: {'; '.join(stops) or 'none'}.",
        )
        return {"ok": True}

    return router
