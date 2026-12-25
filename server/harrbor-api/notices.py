"""Messages from server apps, for Harrbor to show on the phone and PC.

Each source is an app on this server that Harrbor's own features live in. One
that is stopped or missing just has nothing to say.
"""

from __future__ import annotations

import time
from dataclasses import dataclass
from datetime import datetime, timezone
from typing import Any, Callable

import httpx
from fastapi import APIRouter, Depends

CACHE_SECONDS = 60
MOST = 50


@dataclass(frozen=True)
class NoticesConfig:
    require_auth: Callable[..., Any]
    wealthfolio_url: str = "http://wealthfolio_harrbor-wealthfolio-1:8088"
    transport: httpx.BaseTransport | None = None
    clock: Callable[[], float] = time.monotonic


def _money(value: Any, currency: str) -> str:
    amount = float(value)
    return f"{currency} {amount:,.0f}" if abs(amount) >= 1000 else f"{currency} {amount:,.2f}"


def _dip(alert: dict[str, Any]) -> dict[str, str]:
    at = datetime.fromisoformat(alert["at"].replace("Z", "+00:00")).astimezone(timezone.utc)
    high_day = datetime.fromisoformat(alert["highDate"])
    currency = str(alert["currency"])
    return {
        "id": str(alert["id"]),
        "app": "wealthfolio:harrbor",
        "title": f"{alert['name']} is down {alert['level']}%",
        "message": (
            f"Now {_money(alert['price'], currency)}. It was {_money(alert['high'], currency)} "
            f"on {high_day.day} {high_day:%B}."
        ),
        # One fixed form, so the apps can compare it as text.
        "at": at.strftime("%Y-%m-%dT%H:%M:%SZ"),
    }


def create_notices_router(config: NoticesConfig) -> APIRouter:
    router = APIRouter(prefix="/api/v1/notices", dependencies=[Depends(config.require_auth)])
    http = httpx.Client(transport=config.transport, timeout=httpx.Timeout(8.0, connect=3.0))
    kept: dict[str, Any] = {"until": 0.0, "notices": []}

    def collect() -> list[dict[str, str]]:
        try:
            reply = http.get(f"{config.wealthfolio_url}/api/v1/harrbor/alerts")
            reply.raise_for_status()
            alerts = reply.json()
        except (httpx.HTTPError, ValueError):
            return []
        found = []
        for alert in alerts if isinstance(alerts, list) else []:
            try:
                found.append(_dip(alert))
            except (KeyError, TypeError, ValueError, AttributeError):
                continue
        return sorted(found, key=lambda n: n["at"], reverse=True)[:MOST]

    @router.get("")
    def notices() -> dict[str, Any]:
        """Newest first."""
        if config.clock() >= kept["until"]:
            kept["notices"] = collect()
            kept["until"] = config.clock() + CACHE_SECONDS
        return {"notices": kept["notices"]}

    return router
