"""Automation in Harrbor's Photos: what waits, what is done, its settings, and rules.

The work itself is done by Foto Scale, which runs beside Harrbor and has no
page of its own in Harrbor any more. Nothing here shows its name.
"""

from __future__ import annotations

import json
import os
import re
import secrets
import threading
import time
from collections.abc import Callable
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import httpx
from fastapi import APIRouter, Depends, HTTPException, Response
from pydantic import BaseModel

from photos import MODES, WORK_TAGS, Library

# What can be set in Photos. Keys and addresses are not among them.
SETTINGS = (
    "upscale_model", "upscale_factor", "max_megapixels", "output_format", "webp_quality", "jpegli_distance",
    "stack_original", "share_ask", "share_mode", "share_album", "paused", "remind_hours",
)


@dataclass(frozen=True)
class AutomationConfig:
    require_auth: Callable[..., Any]
    library: Library
    file: Path
    worker_url: str
    # Where the browser extension sends pictures.
    address: str = "https://foto-scale.harrbor.com"
    every: float = 0
    transport: httpx.BaseTransport | None = None


class Rule(BaseModel):
    album: str
    mode: str


class Link(BaseModel):
    url: str
    mode: str = "save"
    album: str = ""


class Rules:
    """"Whatever is put in this album": looks for new pictures there."""

    def __init__(self, file: Path, library: Library) -> None:
        self._file, self._library, self._guard = file, library, threading.Lock()
        # Seen once. A result that is just being saved has no tag and no stack yet,
        # so a picture counts as new when it is the same a look later.
        self._once: set[tuple[str, str]] = set()

    def _read(self) -> list[dict[str, Any]]:
        try:
            return json.loads(self._file.read_text(encoding="utf-8"))["rules"]
        except (OSError, ValueError, KeyError):
            return []

    def _write(self, rules: list[dict[str, Any]]) -> None:
        new = self._file.with_suffix(".new")
        new.write_text(json.dumps({"rules": rules}), encoding="utf-8")
        os.replace(new, self._file)

    def told(self) -> list[dict[str, str]]:
        with self._guard:
            rules = self._read()
        if not rules:
            return []
        names = {a["id"]: a["name"] for a in self._library.albums()}
        # One of an album that is gone does nothing.
        return [{"id": r["id"], "album": r["album"], "name": names[r["album"]], "mode": r["mode"], "label": MODES[r["mode"]]}
                for r in rules if r["album"] in names]

    def add(self, album: str, mode: str) -> None:
        # What is there already stays as it is.
        seen = [row[0] for row in self._library.pictures(album)]
        with self._guard:
            rules = [r for r in self._read() if r["album"] != album]
            self._write([*rules, {"id": secrets.token_hex(6), "album": album, "mode": mode, "seen": seen}])

    def remove(self, rule: str) -> None:
        with self._guard:
            self._write([r for r in self._read() if r["id"] != rule])

    def look(self) -> int:
        """Starts the work on what is new. How many."""
        with self._guard:
            rules = self._read()
        if not rules:
            return 0
        once, self._once = self._once, set()
        started, names = 0, {a["id"]: a["name"] for a in self._library.albums()}
        for rule in rules:
            if rule["album"] not in names:
                continue
            seen = set(rule["seen"])
            for picture, _, _, video, stack, *_ in self._library.pictures(rule["album"]):
                if picture in seen:
                    continue
                if (rule["id"], picture) not in once:
                    self._once.add((rule["id"], picture))
                    continue
                # A stack has its other version already, and one that has been
                # through Automation is not sent again.
                if not video and stack == 1 and not self._library.picture(picture)["work"]:
                    tag = f"{WORK_TAGS}/{MODES[rule['mode']]}/{names[rule['album']].replace('/', '-').strip()}"
                    self._library.tag([picture], tag, None)
                    started += 1
                with self._guard:
                    # Noted one by one, so a restart does not begin again.
                    now = self._read()
                    for r in now:
                        if r["id"] == rule["id"]:
                            r["seen"].append(picture)
                    self._write(now)
        return started


def create_automation_router(config: AutomationConfig) -> APIRouter:
    router = APIRouter(prefix="/api/v1/automation", dependencies=[Depends(config.require_auth)])
    http = httpx.Client(base_url=config.worker_url, transport=config.transport, timeout=httpx.Timeout(60.0, connect=3.0))
    rules = Rules(config.file, config.library)

    def ask(method: str, path: str, **more: Any) -> httpx.Response:
        try:
            answer = http.request(method, path, **more)
        except httpx.HTTPError:
            raise HTTPException(status_code=503, detail="Automation is not running on your server.")
        if answer.status_code >= 400:
            try:
                why = str(answer.json()["error"]).strip()
            except (ValueError, KeyError, TypeError):
                why = ""
            why = why[:1].upper() + why[1:] + ("" if why.endswith(".") else ".") if why else "That did not work."
            raise HTTPException(status_code=answer.status_code if answer.status_code in (400, 404) else 502, detail=why)
        return answer

    @router.get("")
    def status(view: str = "todo", page: int = 1) -> dict[str, Any]:
        s = ask("GET", "/api/status", params={"view": view, "page": page}).json()
        counts = s["counts"]
        return {
            "view": view, "page": s["page"], "pages": s["pages"], "paused": s["paused"],
            "counts": {
                "todo": sum(counts[k] for k in ("queued", "waiting", "upscaling", "upscaled")),
                "finished": counts["finished"], "failed": counts["failed"], "waiting": counts["waiting"],
            },
            "pc": {"here": time.time() - (s["pc"]["seen"] or 0) < 120, "seen": int(s["pc"]["seen"] or 0), "problem": s["pc"]["problem"] or ""},
            "jobs": [
                {
                    "id": j["id"], "name": j.get("filename") or j.get("source_url") or f"Picture {j['id']}", "state": j["state"],
                    "mode": j["mode"], "label": MODES.get(j["mode"], "Save"), "album": j.get("album_name") or "",
                    "note": j.get("note") or "", "error": j.get("error") or "", "thumb": bool(j.get("thumb")),
                    "read": bool(j.get("width")), "queued_there": bool(j.get("queued_there")),
                    "from_mb": j.get("reduced_from_mb"), "to_mb": j.get("reduced_mb"),
                    "picture": j.get("final_asset") or j.get("orig_asset") or "",
                }
                for j in s["jobs"]
            ],
        }

    @router.get("/jobs/{job}")
    def one(job: int) -> dict[str, Any]:
        return {"events": [{"at": int(e["at"]), "text": e["text"]} for e in ask("GET", f"/api/jobs/{job}").json()["events"]]}

    @router.get("/jobs/{job}/thumb")
    def thumb(job: int) -> Response:
        return Response(ask("GET", f"/api/jobs/{job}/thumb").content, media_type="image/jpeg",
                        headers={"Cache-Control": "private, max-age=86400"})

    @router.post("/jobs/{job}/retry")
    def retry(job: int) -> dict[str, Any]:
        ask("POST", f"/api/jobs/{job}/retry")
        return {"done": True}

    @router.delete("/jobs/{job}")
    def remove(job: int) -> dict[str, Any]:
        ask("DELETE", f"/api/jobs/{job}")
        return {"done": True}

    @router.post("/links", status_code=201)
    def link(asked: Link) -> dict[str, Any]:
        if not re.match(r"https?://", asked.url.strip()):
            raise HTTPException(status_code=400, detail="That is not a link to a picture or post.")
        return {"job": ask("POST", "/api/upload", data={"url": asked.url.strip(), "mode": asked.mode or "save", "album": asked.album}).json().get("job")}

    @router.get("/settings")
    def settings() -> dict[str, Any]:
        s = ask("GET", "/api/settings").json()
        return {"settings": {k: s["settings"][k] for k in SETTINGS if k in s["settings"]}, "models": s["models"], "factors": s["factors"]}

    @router.put("/settings")
    def change(asked: dict[str, Any]) -> dict[str, Any]:
        if set(asked) - set(SETTINGS):
            raise HTTPException(status_code=400, detail="This cannot be changed here.")
        ask("PUT", "/api/settings", json=asked)
        return settings()

    @router.get("/rules")
    def all_rules() -> dict[str, Any]:
        return {"rules": rules.told()}

    @router.post("/rules", status_code=201)
    def add_rule(asked: Rule) -> dict[str, Any]:
        if asked.mode not in MODES or asked.album not in {a["id"] for a in config.library.albums()}:
            raise HTTPException(status_code=400, detail="Choose an album and what to do.")
        rules.add(asked.album, asked.mode)
        return all_rules()

    @router.delete("/rules/{rule}")
    def remove_rule(rule: str) -> dict[str, Any]:
        rules.remove(rule)
        return all_rules()

    @router.get("/extension/{kind}")
    def extension(kind: str) -> Response:
        if kind not in ("chrome", "firefox"):
            raise HTTPException(status_code=404, detail="There is no such extension.")
        answer = ask("GET", f"/api/extension/{kind}", params={"address": config.address})
        return Response(answer.content, media_type="application/zip", headers={"Cache-Control": "no-store"})

    def watch() -> None:
        while True:
            time.sleep(config.every)
            try:
                rules.look()
            except (HTTPException, httpx.HTTPError, OSError, KeyError):
                pass  # restarting, or not connected

    if config.every:
        threading.Thread(target=watch, name="automation-rules", daemon=True).start()

    return router
