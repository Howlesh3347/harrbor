"""What Harrbor adds to other apps, each with a switch.

Immich reads its switches from a file that Harrbor writes. Wealthfolio keeps its
own, and is asked over the private Docker network.
"""

from __future__ import annotations

import json
import os
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Callable

import httpx
from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel

IMMICH = [
    ("grid_zoom", "Larger pictures", "Pinch to change their size, or Ctrl and the mouse wheel on a PC."),
    ("smooth_swipe", "Swipe that follows your finger", "The next picture slides in beside this one. Also with the mouse."),
    ("no_arrows", "No arrows beside a picture", "Swipe, drag with the mouse, or use the arrow keys."),
    ("compare", "Compare pictures in a stack", "A button in the viewer: slider, side by side, or one at a time."),
    ("stack_count", "Small stack numbers", "A round number instead of the large icon."),
    ("album_stacks", "Stacks in albums", "Pictures of a stack show as one, as on the main page."),
    ("phone_viewer", "Back goes one step", "First out of the info, then out of the picture. On a phone the info fills the screen."),
    ("newest_first", "Newest previews first", "After a large upload the pictures at the top are ready first."),
]
# These come with Harrbor's build of Immich's pages, made for each version.
IMMICH_BUILT = {"grid_zoom", "smooth_swipe", "no_arrows", "stack_count", "album_stacks", "phone_viewer"}

WEALTHFOLIO = [
    ("live_prices", "Frequent price updates", "Without it, prices refresh every six hours."),
    ("psx_prices", "Pakistan Stock Exchange", "Finds PSX companies and follows their prices. Data by PSX Lens (psxlens.com)."),
    ("gold_tola", "Gold by the tola", "Follows the world gold price in your currency."),
    ("dip_alerts", "Dip alerts", "Tells you when something falls below its recent high."),
    ("deposit_split", "Monthly deposit split", "A part to invest and a part kept for dips."),
]


@dataclass(frozen=True)
class FeaturesConfig:
    require_auth: Callable[..., Any]
    log_event: Callable[[str, str, str], None]
    immich_dir: Path = Path("/immich-web")
    immich_url: str = "http://immich_migrated-immich-1:2283"
    wealthfolio_url: str = "http://wealthfolio_harrbor-wealthfolio-1:8088"
    transport: httpx.BaseTransport | None = None


class Switch(BaseModel):
    on: bool


def create_features_router(config: FeaturesConfig) -> APIRouter:
    router = APIRouter(prefix="/api/v1/app-features", dependencies=[Depends(config.require_auth)])
    http = httpx.Client(transport=config.transport, timeout=httpx.Timeout(8.0, connect=2.0))
    file = config.immich_dir / "features.json"

    def immich_off() -> set[str]:
        try:
            return set(json.loads(file.read_text(encoding="utf-8"))["off"])
        except (OSError, ValueError, KeyError, TypeError):
            return set()

    def immich() -> dict[str, Any] | None:
        if not config.immich_dir.is_dir():
            return None
        off, note, built = immich_off(), "", True
        # Without swiping the arrows are needed, so they stay.
        waits = {"no_arrows": "Waits for Swipe that follows your finger."} if "smooth_swipe" in off else {}
        try:
            v = http.get(f"{config.immich_url}/api/server/version").raise_for_status().json()
            version = f"v{v['major']}.{v['minor']}.{v['patch']}"
            built = (config.immich_dir / f"www-{version}").is_dir()
            if not built:
                note = f"Being made ready for Immich {version[1:]}. That can take an hour after an update."
        except (httpx.HTTPError, ValueError, KeyError):
            note = "Immich is not answering. It may be restarting."
        return {
            "app": "immich",
            "name": "Immich",
            "note": note,
            "features": [
                {"id": i, "title": t, "about": waits.get(i, a), "on": i not in off, "ready": built or i not in IMMICH_BUILT}
                for i, t, a in IMMICH
            ],
        }

    def wealthfolio(known: list[dict[str, Any]] | None = None) -> dict[str, Any] | None:
        try:
            known = known or http.get(f"{config.wealthfolio_url}/api/v1/harrbor/features").raise_for_status().json()
            by_id = {f["id"]: f for f in known}
        except (httpx.HTTPError, ValueError, KeyError, TypeError):
            return None  # not installed, or without the features
        names = {i: t for i, t, _ in WEALTHFOLIO}

        def about(feature: dict[str, Any], text: str) -> str:
            for key, words in (("pausedBy", "Waits for"), ("without", "Works better with")):
                if missing := [names.get(i, i) for i in feature.get(key) or []]:
                    return f"{words} {', '.join(missing)}."
            return text

        return {
            "app": "wealthfolio",
            "name": "Wealthfolio",
            "note": "",
            "features": [
                {"id": i, "title": t, "about": about(by_id[i], a), "on": bool(by_id[i]["on"]), "ready": True}
                for i, t, a in WEALTHFOLIO
                if i in by_id
            ],
        }

    @router.get("")
    def features() -> dict[str, Any]:
        return {"apps": [a for a in (immich(), wealthfolio()) if a]}

    @router.put("/{app}/{feature}")
    def switch(app: str, feature: str, to: Switch) -> dict[str, Any]:
        if app == "immich" and feature in {i for i, _, _ in IMMICH} and config.immich_dir.is_dir():
            off = immich_off()
            (off.discard if to.on else off.add)(feature)
            # Always the same length: Immich's web server remembers it.
            text = json.dumps({"off": sorted(off)}).ljust(1024)
            new = file.with_suffix(".new")
            new.write_text(text, encoding="utf-8")
            os.chmod(new, 0o644)
            os.replace(new, file)
            changed = immich()
        elif app == "wealthfolio" and feature in {i for i, _, _ in WEALTHFOLIO}:
            try:
                reply = http.put(f"{config.wealthfolio_url}/api/v1/harrbor/features/{feature}", json={"on": to.on})
                changed = wealthfolio(reply.raise_for_status().json())
            except (httpx.HTTPError, ValueError):
                raise HTTPException(status_code=503, detail="Wealthfolio is not answering.")
        else:
            raise HTTPException(status_code=404, detail="There is no such feature.")
        config.log_event("apps", "INFO", f"{app}: {feature} switched {'on' if to.on else 'off'}.")
        return {"app": changed}

    return router
