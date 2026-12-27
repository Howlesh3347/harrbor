"""Server apps for Harrbor: list, search, install, start, stop, update and
remove the apps that Runtipi runs on this server.

Harrbor talks to Runtipi's own agent interface (`/api/mcp`) over the private
Docker network. The access key is made by the owner in Runtipi, pasted once in
Harrbor, checked, and kept in the data folder. It is never sent back.
"""

from __future__ import annotations

import itertools
import json
import os
import re
import time
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Callable
from urllib.parse import urlsplit, urlunsplit

import httpx
from fastapi import APIRouter, Depends, HTTPException
from fastapi.responses import Response

KEY_PATTERN = re.compile(r"rtm_[a-f0-9-]{36}_[A-Za-z0-9_-]{43}")
UPDATES_EVERY = 300.0  # seconds
URN_PATTERN = re.compile(r"[a-zA-Z0-9_-]+:[a-zA-Z0-9_-]+")
OPERATION_PATTERN = re.compile(r"[a-fA-F0-9-]{36}")
ADDRESS_PATTERN = re.compile(r"[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?")
# Addresses that already belong to something else.
RESERVED = {"api", "mcp", "www", "runtipi", "harrbor", "office", "mail"}
# Apps in Harrbor's own store have no sign-in of their own.
OWN_STORE = "harrbor"
ACTIONS = {"start", "stop", "restart", "update", "uninstall"}


@dataclass(frozen=True)
class ServerAppsConfig:
    require_auth: Callable[..., Any]
    log_event: Callable[[str, str, str], None]
    data_dir: Path
    base_url: str = "http://runtipi:3000"
    domain: str = "harrbor.com"
    transport: httpx.BaseTransport | None = None


def _fail(status: int, code: str, message: str) -> HTTPException:
    # Never 401: the app reads that as its own sign-in having ended.
    return HTTPException(status_code=status, detail={"code": code, "message": message})


class RuntipiClient:
    """One call at a time to Runtipi's agent interface."""

    def __init__(self, config: ServerAppsConfig) -> None:
        self._config = config
        self._ids = itertools.count(1)
        self._http = httpx.Client(
            base_url=config.base_url,
            transport=config.transport,
            timeout=httpx.Timeout(60.0, connect=4.0),
            # Runtipi only accepts names it knows; this one is always allowed.
            headers={"Host": "localhost"},
        )

    @property
    def key_file(self) -> Path:
        return self._config.data_dir / "runtipi_key"

    def key(self) -> str:
        try:
            return self.key_file.read_text(encoding="utf-8").strip()
        except FileNotFoundError:
            return ""

    def save_key(self, key: str) -> None:
        self.key_file.parent.mkdir(parents=True, exist_ok=True)
        temp = self.key_file.with_suffix(".new")
        fd = os.open(temp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(key)
        os.replace(temp, self.key_file)

    def forget_key(self) -> None:
        self.key_file.unlink(missing_ok=True)

    def call(self, tool: str, arguments: dict[str, Any] | None = None, key: str | None = None) -> dict[str, Any]:
        key = key or self.key()
        if not key:
            raise _fail(409, "not_connected", "Connect Runtipi first.")
        try:
            response = self._http.post(
                "/api/mcp",
                headers={
                    "Authorization": f"Bearer {key}",
                    "Accept": "application/json, text/event-stream",
                    "MCP-Protocol-Version": "2025-06-18",
                },
                json={
                    "jsonrpc": "2.0",
                    "id": next(self._ids),
                    "method": "tools/call",
                    "params": {"name": tool, "arguments": arguments or {}},
                },
            )
        except httpx.HTTPError:
            raise _fail(503, "offline", "Runtipi is not answering. It may be restarting.")
        if response.status_code in (401, 403):
            raise _fail(409, "key_rejected", "Runtipi no longer accepts this access key. Make a new one and connect again.")
        if response.status_code >= 400:
            raise _fail(502, "failed", f"Runtipi answered with an error ({response.status_code}).")
        message = _read_message(response)
        if "error" in message:
            raise _fail(502, "failed", str(message["error"].get("message") or "Runtipi could not do that."))
        result = message.get("result") or {}
        content = result.get("structuredContent")
        if result.get("isError"):
            raise _fail(400, "refused", _error_text(result))
        if not isinstance(content, dict):
            raise _fail(502, "failed", "Runtipi sent an answer Harrbor could not read.")
        return content

    def logo(self, urn: str) -> bytes | None:
        try:
            response = self._http.get(f"/api/marketplace/apps/{urn}/image")
        except httpx.HTTPError:
            return None
        return response.content if response.status_code == 200 else None


def _read_message(response: httpx.Response) -> dict[str, Any]:
    """The answer, sent as plain JSON or as a one-message event stream."""
    try:
        if "text/event-stream" not in response.headers.get("content-type", ""):
            data = response.json()
            return data if isinstance(data, dict) else {}
        for block in re.split(r"\r?\n\r?\n", response.text):
            lines = [l[5:].lstrip() for l in block.splitlines() if l.startswith("data:")]
            data = json.loads("\n".join(lines)) if lines else None
            if isinstance(data, dict) and ("result" in data or "error" in data):
                return data
    except ValueError:
        pass
    return {}


def _error_text(result: dict[str, Any]) -> str:
    error = (result.get("structuredContent") or {}).get("error") or {}
    text = str(error.get("message") or "Runtipi could not do that.")
    try:
        inner = json.loads(text)
        text = str(inner.get("message") or text)
    except (ValueError, AttributeError):
        pass
    return text


def _field(raw: dict[str, Any]) -> dict[str, Any]:
    return {
        "id": raw["env_variable"],
        "label": raw.get("label") or raw["env_variable"],
        "type": raw.get("type") or "text",
        "hint": raw.get("hint") or "",
        "placeholder": raw.get("placeholder") or "",
        "required": bool(raw.get("required")),
        "default": raw.get("default"),
        "options": raw.get("options") or [],
        "min": raw.get("min"),
        "max": raw.get("max"),
    }


def build_form(info: dict[str, Any], values: dict[str, Any], *, address: str, domain: str, protect: bool) -> dict[str, Any]:
    """Runtipi's install form. The app is reached only through its address: no
    port is opened on the server."""
    fields = {f["env_variable"]: f for f in info.get("form_fields") or []}
    unknown = set(values) - set(fields)
    if unknown:
        raise _fail(400, "invalid", f"Unknown setting: {sorted(unknown)[0]}")
    form: dict[str, Any] = {"openPort": False}
    for key, field in fields.items():
        value = values.get(key)
        if value in (None, ""):
            if field.get("default") is not None:
                value = field["default"]
            elif field.get("required") and field.get("type") != "random":
                raise _fail(400, "invalid", f"{field.get('label') or key} is needed.")
            else:
                continue
        if field.get("type") == "number" and not isinstance(value, bool):
            try:
                value = float(value) if "." in str(value) else int(value)
            except ValueError:
                raise _fail(400, "invalid", f"{field.get('label') or key} must be a number.")
        form[key] = value
    if info.get("exposable") and not info.get("no_gui"):
        if not ADDRESS_PATTERN.fullmatch(address):
            raise _fail(400, "invalid", "Use letters, numbers and dashes for the address.")
        if address in RESERVED:
            raise _fail(400, "invalid", f"{address}.{domain} is already used. Choose another address.")
        form.update(exposed=True, domain=f"{address}.{domain}", enableAuth=protect)
    return form


def public_address(app: dict[str, Any]) -> str | None:
    """Where an app is opened. Runtipi may add the port it listens on behind our
    entrance; from outside every app is on the normal one."""
    url = urlsplit(str((app.get("accessUrls") or {}).get("exposed") or ""))
    if not url.hostname:
        return None
    return urlunsplit(("https", url.hostname, url.path, url.query, ""))


def create_server_apps_router(config: ServerAppsConfig) -> APIRouter:
    client = RuntipiClient(config)
    router = APIRouter(prefix="/api/v1/apps", dependencies=[Depends(config.require_auth)])

    def checked(urn: str) -> str:
        if not URN_PATTERN.fullmatch(urn):
            raise _fail(400, "invalid", "Unknown app.")
        return urn

    @router.get("/connection")
    def connection() -> dict[str, Any]:
        if not client.key():
            return {"connected": False, "code": "not_connected", "message": ""}
        try:
            client.call("list_apps")
            return {"connected": True, "code": "", "message": ""}
        except HTTPException as exc:
            return {"connected": False, **exc.detail}

    @router.put("/connection")
    def connect(payload: dict[str, Any]) -> dict[str, Any]:
        key = str(payload.get("key") or "").strip()
        if not KEY_PATTERN.fullmatch(key):
            raise _fail(400, "invalid", "That is not a Runtipi access key. It starts with rtm_.")
        client.call("list_apps", key=key)
        client.save_key(key)
        config.log_event("apps", "INFO", "Connected Runtipi.")
        return {"connected": True, "code": "", "message": ""}

    @router.delete("/connection")
    def disconnect() -> dict[str, Any]:
        client.forget_key()
        config.log_event("apps", "INFO", "Disconnected Runtipi.")
        return {"connected": False, "code": "not_connected", "message": ""}

    # App and installed version: the newer version, or empty. Runtipi only tells
    # it per app, so it is asked once in a while.
    newer: dict[tuple[str, Any], tuple[float, str]] = {}

    def newer_version(app: dict[str, Any]) -> str:
        key = (app["urn"], app.get("version"))
        at, version = newer.get(key, (0.0, ""))
        if time.monotonic() - at < UPDATES_EVERY and at:
            return version
        try:
            meta = client.call("get_app", {"urn": app["urn"]}).get("metadata") or {}
            version = str(meta.get("latestDockerVersion") or "new") \
                if (meta.get("latestVersion") or 0) > (app.get("version") or 0) else ""
        except HTTPException:
            pass  # What was known still counts.
        newer[key] = (time.monotonic(), version)
        return version

    @router.get("")
    def installed() -> dict[str, Any]:
        apps = client.call("list_apps").get("apps") or []
        with ThreadPoolExecutor(max_workers=4) as pool:
            updates = list(pool.map(newer_version, apps))
        return {
            "apps": [
                {"urn": a["urn"], "name": a["name"], "status": a["status"], "url": public_address(a), "update": u}
                for a, u in zip(apps, updates)
            ]
        }

    @router.get("/search")
    def search(q: str = "", cursor: str = "", category: str = "") -> dict[str, Any]:
        args: dict[str, Any] = {"pageSize": 36}
        if q.strip():
            args["query"] = q.strip()[:80]
        if cursor:
            args["cursor"] = cursor
        if category:
            if not re.fullmatch(r"[a-z]{2,20}", category):
                raise _fail(400, "invalid", "Unknown category.")
            args["category"] = category
        found = client.call("search_apps", args)
        return {
            "apps": [
                {
                    "urn": a["urn"],
                    "name": a["name"],
                    "summary": a.get("short_desc") or "",
                    "compatible": (a.get("compatibility") or {}).get("compatible") is not False,
                }
                for a in found.get("data") or []
            ],
            "total": found.get("total") or 0,
            "cursor": found.get("nextCursor") or "",
        }

    @router.get("/operations/{operation_id}")
    def operation(operation_id: str) -> dict[str, Any]:
        if not OPERATION_PATTERN.fullmatch(operation_id):
            raise _fail(400, "invalid", "Unknown task.")
        data = client.call("get_operation", {"operationId": operation_id})
        return {k: data.get(k) or "" for k in ("status", "phase", "message", "command", "urn")}

    @router.get("/{urn}")
    def details(urn: str) -> dict[str, Any]:
        data = client.call("get_app", {"urn": checked(urn)})
        info, app, meta = data.get("info") or {}, data.get("app"), data.get("metadata") or {}
        latest = meta.get("latestVersion") or 0
        return {
            "urn": urn,
            "name": info.get("name") or urn,
            "summary": info.get("short_desc") or "",
            "description": info.get("description") or "",
            "version": str(info.get("version") or ""),
            "author": info.get("author") or "",
            "website": info.get("website") or info.get("source") or "",
            "compatible": (data.get("compatibility") or {}).get("compatible") is not False,
            "has_address": bool(info.get("exposable")) and not info.get("no_gui"),
            "address": re.sub(r"[^a-z0-9-]", "-", urn.split(":")[0].lower()).strip("-"),
            "domain": config.domain,
            "must_protect": urn.endswith(f":{OWN_STORE}"),
            "status": app.get("status") if app else None,
            "url": public_address(data),
            "update_available": bool(app) and latest > (app.get("version") or 0),
            "new_version": str(meta.get("latestDockerVersion") or ""),
            # Runtipi makes random values itself.
            "fields": [_field(f) for f in info.get("form_fields") or [] if f.get("type") != "random"],
        }

    @router.get("/{urn}/logo")
    def logo(urn: str) -> Response:
        image = client.logo(checked(urn))
        if image is None:
            raise HTTPException(status_code=404, detail="No logo")
        return Response(image, media_type="image/jpeg", headers={"Cache-Control": "private, max-age=86400"})

    @router.post("/{urn}/install")
    def install(urn: str, payload: dict[str, Any]) -> dict[str, Any]:
        info = client.call("get_app", {"urn": checked(urn)}).get("info") or {}
        form = build_form(
            info,
            dict(payload.get("values") or {}),
            address=str(payload.get("address") or "").strip().lower(),
            domain=config.domain,
            protect=payload.get("protect") is not False or urn.endswith(f":{OWN_STORE}"),
        )
        started = client.call("install_app", {"urn": urn, "form": form})
        config.log_event("apps", "INFO", f"Installing {info.get('name') or urn}.")
        return {"operation": started["operationId"]}

    @router.post("/{urn}/{action}")
    def act(urn: str, action: str) -> dict[str, Any]:
        if action not in ACTIONS:
            raise HTTPException(status_code=404, detail="Not found")
        args: dict[str, Any] = {"urn": checked(urn)}
        if action == "uninstall":
            args["removeBackups"] = False
        if action == "update":
            args["performBackup"] = True
        started = client.call(f"{action}_app", args)
        config.log_event("apps", "INFO", f"{action.capitalize()}: {urn.split(':')[0]}.")
        return {"operation": started["operationId"]}

    router.installed = installed  # for news.py
    return router
