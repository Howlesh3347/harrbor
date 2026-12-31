"""What Harrbor adds to other apps, each with a switch.

Wealthfolio keeps them itself, and is asked over the private Docker network.
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import Any, Callable

import httpx
from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel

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
    wealthfolio_url: str = "http://wealthfolio_harrbor-wealthfolio-1:8088"
    transport: httpx.BaseTransport | None = None


class Switch(BaseModel):
    on: bool


def create_features_router(config: FeaturesConfig) -> APIRouter:
    router = APIRouter(prefix="/api/v1/app-features", dependencies=[Depends(config.require_auth)])
    http = httpx.Client(transport=config.transport, timeout=httpx.Timeout(8.0, connect=2.0))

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
        return {"apps": [a for a in (wealthfolio(),) if a]}

    @router.put("/{app}/{feature}")
    def switch(app: str, feature: str, to: Switch) -> dict[str, Any]:
        if app == "wealthfolio" and feature in {i for i, _, _ in WEALTHFOLIO}:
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
