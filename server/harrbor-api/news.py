"""What the phone and the PC want to know without being opened: how pictures are
getting on in Foto Scale, and what can be updated.
"""

from __future__ import annotations

import re
import time
from dataclasses import dataclass
from typing import Any, Callable

import httpx
from fastapi import APIRouter, Depends, HTTPException, Response

RELEASES_EVERY = 900.0  # seconds; GitHub allows 60 questions an hour


@dataclass(frozen=True)
class NewsConfig:
    require_auth: Callable[..., Any]
    installed_apps: Callable[[], dict[str, Any]]
    foto_scale_url: str = "http://foto-scale_harrbor-foto-scale-1:8765"
    releases_url: str = "https://api.github.com/repos/Howlesh3347/harrbor/releases?per_page=5"
    transport: httpx.BaseTransport | None = None
    clock: Callable[[], float] = time.monotonic


def _order(version: str) -> tuple[int, ...]:
    return tuple(int(n) for n in re.findall(r"\d+", version)[:3])


def create_news_router(config: NewsConfig) -> APIRouter:
    router = APIRouter(prefix="/api/v1/news", dependencies=[Depends(config.require_auth)])
    http = httpx.Client(transport=config.transport, timeout=httpx.Timeout(15.0, connect=3.0), follow_redirects=True)
    kept: dict[str, Any] = {"until": 0.0, "harrbor": None}

    @router.get("/pictures")
    def pictures(ids: str = "", since: float | None = None) -> dict[str, Any]:
        """The pictures asked for, and those that were finished or failed after `since`."""
        wanted = {int(i) for i in ids.split(",")[:200] if i.strip().isdigit()}
        try:
            reply = http.get(f"{config.foto_scale_url}/api/status", params={"limit": 200})
            reply.raise_for_status()
            state = reply.json()
            jobs = state["jobs"]
        except (httpx.HTTPError, ValueError, KeyError):
            raise HTTPException(status_code=503, detail="Automation is not running on your server.")
        found = []
        for job in jobs:
            news = since is not None and job["mode"] != "save" and (
                (job["state"] == "finished" and (job.get("finished") or 0) > since)
                or (job["state"] == "failed" and (job.get("updated") or 0) > since)
            )
            if job["id"] in wanted or news:
                found.append({
                    "id": job["id"], "state": job["state"], "mode": job["mode"],
                    "name": job.get("filename") or "", "album": job.get("album_name") or "",
                    "problem": job.get("error") or "",
                })
        # Finished long ago, or removed.
        gone = wanted - {p["id"] for p in found}
        counts = state.get("counts") or {}
        left = {
            "waiting": counts.get("waiting") or 0,
            "gigapixel": counts.get("upscaling") or 0,
            # Seconds without progress, and after how many hours of that the phone reminds.
            "still": max(0, int(time.time() - (state.get("progress") or time.time()))),
            "hours": state.get("remind_hours") or 0,
            "paused": bool(state.get("paused")),
        }
        return {"now": time.time(), "left": left, "pictures": found + [{"id": i, "state": "gone"} for i in sorted(gone)]}

    @router.get("/pictures/{job}/preview")
    def preview(job: int) -> Response:
        try:
            reply = http.get(f"{config.foto_scale_url}/api/jobs/{job}/thumb")
        except httpx.HTTPError:
            raise HTTPException(status_code=503, detail="Automation is not running on your server.")
        if reply.status_code != 200:
            raise HTTPException(status_code=404, detail="No preview.")
        return Response(reply.content, media_type="image/jpeg", headers={"Cache-Control": "private, max-age=86400"})

    def harrbor() -> dict[str, str] | None:
        """The newest Harrbor for Android, with its checksum."""
        if config.clock() < kept["until"]:
            return kept["harrbor"]
        kept["until"] = config.clock() + RELEASES_EVERY
        try:
            reply = http.get(config.releases_url, headers={"Accept": "application/vnd.github+json"})
            reply.raise_for_status()
            newest = None
            for release in reply.json():
                files = {a["name"]: a["browser_download_url"] for a in release.get("assets") or []}
                apk = next((n for n in files if n.endswith("-android-universal.apk")), None)
                if release.get("draft") or release.get("prerelease") or not apk or "SHA256SUMS.txt" not in files:
                    continue
                if newest is None or _order(release["tag_name"]) > _order(newest[0]):
                    newest = (release["tag_name"], apk, files)
            if newest:
                tag, apk, files = newest
                sums = http.get(files["SHA256SUMS.txt"])
                sums.raise_for_status()
                sha = next(line.split()[0] for line in sums.text.splitlines() if line.strip().endswith(apk))
                kept["harrbor"] = {"version": tag.lstrip("v"), "url": files[apk], "sha256": sha.lower()}
        except (httpx.HTTPError, ValueError, KeyError, StopIteration):
            pass  # What was known still counts.
        return kept["harrbor"]

    @router.get("/updates")
    def updates() -> dict[str, Any]:
        try:
            apps = config.installed_apps()["apps"]
        except HTTPException:
            apps = []
        return {
            "harrbor": harrbor(),
            "apps": [{"urn": a["urn"], "name": a["name"], "version": a["update"]} for a in apps if a.get("update")],
        }

    return router
