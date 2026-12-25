"""One sign-in for every server app.

Runtipi's router asks `/sign-in/check` before it lets a visitor into an app. A
visitor without a session is sent to `/sign-in`, which asks for the Harrbor
password and code and looks like the app that was opened. The Harrbor app skips
that page: it swaps its own session for a one-time link.

A browser session only opens apps. It is never accepted as a Harrbor session.
"""

from __future__ import annotations

import hashlib
import io
import json
import re
import secrets
import threading
import time
from collections import deque
from dataclasses import dataclass, field
from datetime import datetime, timedelta, timezone
from html import escape
from pathlib import Path
from typing import Any, Callable
from urllib.parse import quote, urlsplit

from fastapi import APIRouter, Depends, Form, Header, HTTPException, Request
from fastapi.responses import HTMLResponse, PlainTextResponse, RedirectResponse, Response

COOKIE = "__Secure-harrbor"
MODES = ("both", "password")
IDLE_DAYS = 30
TICKET_SECONDS = 60
# Runtipi's own page can install and remove everything, so it always needs both.
ALWAYS_BOTH = "runtipi"
NO_STORE = {"Cache-Control": "no-store"}


@dataclass(frozen=True)
class SignInConfig:
    connect: Callable[[], Any]
    lock: Any
    hash_token: Callable[[str], str]
    auth_row: Callable[[], dict[str, Any]]
    verify_password: Callable[[str, str], bool]
    # The code from the authenticator app, or a recovery code (used up).
    check_code: Callable[[dict[str, Any], str], bool]
    client_ip: Callable[[Request], str]
    rate_check: Callable[[str], None]
    rate_fail: Callable[[str], None]
    log_event: Callable[[str, str, str], None]
    require_auth: Callable[..., Any]
    runtipi: Any
    data_dir: Path
    public_url: str = "https://api.harrbor.com"
    domain: str = "harrbor.com"


@dataclass(frozen=True)
class Look:
    page: str = "#07070A"
    field: str = "#16171C"
    line: str = "#33353D"
    text: str = "#F2F2F4"
    soft: str = "#A2A5AF"
    accent: str = "#007F88"
    on_accent: str = "#FFFFFF"


LOOKS = {
    "harrbor": Look(),
    "immich": Look("#0A0A0A", "#1A1A1C", "#38383C", "#E5E7EB", "#A3A3A3", "#ADCBFA", "#101828"),
    "foto-scale": Look("#151821", "#1D202C", "#383D52", "#EEF0F7", "#A0A7BF", "#FFB155", "#241705"),
    "wealthfolio": Look("#1A1712", "#28241B", "#4A4333", "#F7EFE0", "#B8AD97", "#F2DDB4", "#2E2818"),
}


def look_from_logo(image: bytes) -> Look:
    """The page of an app Harrbor does not know, in the main colour of its logo."""
    import colorsys

    from PIL import Image

    try:
        with Image.open(io.BytesIO(image)) as img:
            data = img.convert("RGB").resize((32, 32)).tobytes()
    except Exception:
        return LOOKS["harrbor"]
    hues = [0.0] * 24
    for i in range(0, len(data), 3):
        h, s, v = colorsys.rgb_to_hsv(*(c / 255 for c in data[i : i + 3]))
        if s >= 0.25 and v >= 0.15:
            hues[int(h * 24) % 24] += s * v
    if max(hues) <= 0:
        return LOOKS["harrbor"]
    hue = (hues.index(max(hues)) + 0.5) / 24

    def shade(light: float, strength: float) -> str:
        return "#" + "".join(f"{round(c * 255):02X}" for c in colorsys.hls_to_rgb(hue, light, strength))

    return Look(shade(0.05, 0.3), shade(0.11, 0.25), shade(0.24, 0.2), "#F2F2F4", shade(0.68, 0.12), shade(0.72, 0.8), shade(0.1, 0.6))


def cut_out(image: bytes) -> bytes:
    """The logo without the plain white around it."""
    from PIL import Image, ImageChops, ImageDraw, ImageFilter

    # Cut at twice the size, so the edges come out smooth.
    size = 384
    with Image.open(io.BytesIO(image)) as img:
        logo = img.convert("RGB").resize((size, size), Image.Resampling.LANCZOS)
    corners = [(0, 0), (size - 1, 0), (0, size - 1), (size - 1, size - 1)]
    if all(min(logo.getpixel(c)) > 228 for c in corners):
        key, marked = (255, 0, 254), logo.copy()
        for corner in corners:
            if marked.getpixel(corner) != key:
                ImageDraw.floodfill(marked, corner, key, thresh=60)
        away = ImageChops.difference(marked, Image.new("RGB", logo.size, key)).split()
        shape = ImageChops.lighter(ImageChops.lighter(away[0], away[1]), away[2]).point(lambda v: 255 if v else 0)
        # The outermost pixels are mixed with the white around them.
        shape = shape.filter(ImageFilter.MinFilter(5))
        logo.putalpha(shape)
        logo = logo.crop(shape.getbbox())
    logo.thumbnail((192, 192), Image.Resampling.LANCZOS)
    out = io.BytesIO()
    logo.save(out, "PNG")
    return out.getvalue()


def browser_name(agent: str) -> str:
    browser = next((name for mark, name in (("Edg", "Edge"), ("OPR", "Opera"), ("Firefox", "Firefox"), ("Chrome", "Chrome"), ("Safari", "Safari")) if mark in agent), "Browser")
    system = next((name for mark, name in (("Windows", "Windows"), ("Android", "Android"), ("iPhone", "iPhone"), ("iPad", "iPad"), ("Mac OS", "Mac"), ("Linux", "Linux")) if mark in agent), "")
    return f"{browser} on {system}" if system else browser


@dataclass
class SignIn:
    """Browser sessions, which app needs what, and one-time links."""

    config: SignInConfig
    _sessions: dict[str, tuple[float, dict[str, Any] | None]] = field(default_factory=dict)
    _tickets: dict[str, tuple[float, str, bool, str]] = field(default_factory=dict)
    _modes: dict[str, str] | None = None
    _addresses: dict[str, tuple[str, str, str]] | None = None
    _logos: dict[str, tuple[bytes, Look]] = field(default_factory=dict)
    _guard: threading.Lock = field(default_factory=threading.Lock)

    def prepare(self) -> None:
        with self.config.lock:
            conn = self.config.connect()
            try:
                conn.executescript(
                    """
                    CREATE TABLE IF NOT EXISTS app_sign_in (app TEXT PRIMARY KEY, mode TEXT NOT NULL);
                    CREATE TABLE IF NOT EXISTS app_addresses (
                        host TEXT PRIMARY KEY, app TEXT NOT NULL, urn TEXT NOT NULL, name TEXT NOT NULL);
                    """
                )
                conn.commit()
            finally:
                conn.close()

    def _query(self, sql: str, args: tuple = (), *, write: bool = False) -> list[dict[str, Any]]:
        with self.config.lock:
            conn = self.config.connect()
            try:
                rows = [dict(r) for r in conn.execute(sql, args).fetchall()]
                if write:
                    conn.commit()
                return rows
            finally:
                conn.close()

    # Which app belongs to an address.

    def addresses(self) -> dict[str, tuple[str, str, str]]:
        if self._addresses is None:
            self._addresses = {r["host"]: (r["app"], r["urn"], r["name"]) for r in self._query("SELECT * FROM app_addresses")}
        return self._addresses

    def refresh_addresses(self) -> list[dict[str, Any]]:
        apps = self.config.runtipi.call("list_apps").get("apps") or []
        found = {}
        for app in apps:
            host = urlsplit(str((app.get("accessUrls") or {}).get("exposed") or "")).hostname
            if host:
                found[host] = (app["urn"].split(":")[0], app["urn"], app["name"])
        if found != self.addresses():
            with self.config.lock:
                conn = self.config.connect()
                try:
                    conn.execute("DELETE FROM app_addresses")
                    conn.executemany("INSERT INTO app_addresses VALUES (?, ?, ?, ?)", [(h, *v) for h, v in found.items()])
                    conn.commit()
                finally:
                    conn.close()
            self._addresses = found
        return apps

    def protected(self, urn: str) -> bool:
        """Whether the router asks Harrbor before it opens this app."""
        app = self.config.runtipi.call("get_app", {"urn": urn}).get("app") or {}
        return app.get("enableAuth") is True

    def app_at(self, host: str) -> tuple[str, str, str]:
        """App id, urn and name. Anything unknown gets the strict rule."""
        host = host.lower().split(":")[0]
        if host in (self.config.domain, f"runtipi.{self.config.domain}"):
            return ALWAYS_BOTH, "", "Runtipi"
        return self.addresses().get(host) or ("", "", "Harrbor")

    # Password and code, or password only.

    def mode(self, app: str) -> str:
        if self._modes is None:
            self._modes = {r["app"]: r["mode"] for r in self._query("SELECT * FROM app_sign_in")}
        return "both" if app in ("", ALWAYS_BOTH) else self._modes.get(app, "both")

    def set_mode(self, app: str, mode: str) -> None:
        self._query(
            "INSERT INTO app_sign_in (app, mode) VALUES (?, ?) ON CONFLICT(app) DO UPDATE SET mode = excluded.mode",
            (app, mode),
            write=True,
        )
        self._modes = None

    def two_factor_on(self) -> bool:
        row = self.config.auth_row()
        return bool(row["totp_enabled"] and row["totp_secret"])

    # Browser sessions.

    def forget_cache(self) -> None:
        self._sessions.clear()

    def session(self, request: Request) -> dict[str, Any] | None:
        token = request.cookies.get(COOKIE, "")
        if not token.startswith("hbw_"):
            return None
        key, now = self.config.hash_token(token), time.monotonic()
        cached = self._sessions.get(key)
        # Apps ask for many files at once.
        if cached and now - cached[0] < 5:
            return cached[1]
        rows = self._query(
            "SELECT s.id, s.two_factor, s.created_at, s.last_used_at, s.parent, p.revoked AS parent_revoked FROM auth_sessions s "
            "LEFT JOIN auth_sessions p ON p.id = s.parent WHERE s.token_hash = ? AND s.revoked = 0 AND s.kind = 'web'",
            (key,),
        )
        found = rows[0] if rows else None
        utc = datetime.now(timezone.utc)
        if found and found["parent"] and found["parent_revoked"] != 0:
            found = None
        if found:
            used = datetime.fromisoformat(found["last_used_at"])
            if utc - used > timedelta(days=IDLE_DAYS):
                found = None
            elif utc - used > timedelta(hours=1):
                self._query("UPDATE auth_sessions SET last_used_at = ? WHERE id = ?", (utc.isoformat(), found["id"]), write=True)
        if len(self._sessions) > 500:
            self._sessions.clear()
        self._sessions[key] = (now, found)
        return found

    def may_enter(self, session: dict[str, Any] | None, app: str) -> bool:
        if session is None:
            return False
        return bool(session["two_factor"]) or self.mode(app) == "password" or not self.two_factor_on()

    def open_session(self, response: Response, device: str, two_factor: bool, parent: str = "") -> None:
        token, now = f"hbw_{secrets.token_hex(24)}", datetime.now(timezone.utc).isoformat()
        self._query(
            "INSERT INTO auth_sessions (id, token_hash, device_name, created_at, last_used_at, revoked, kind, two_factor, parent) "
            "VALUES (?, ?, ?, ?, ?, 0, 'web', ?, ?)",
            (f"sess_{secrets.token_hex(6)}", self.config.hash_token(token), device[:64], now, now, int(two_factor), parent),
            write=True,
        )
        response.set_cookie(
            COOKIE, token, max_age=400 * 86400, domain=self.config.domain, path="/", secure=True, httponly=True, samesite="lax"
        )

    def add_code(self, session_id: str) -> None:
        self._query("UPDATE auth_sessions SET two_factor = 1 WHERE id = ?", (session_id,), write=True)
        self.forget_cache()

    # One-time links for the Harrbor app.

    def make_ticket(self, session: dict[str, Any], to: str) -> str:
        ticket, now = secrets.token_urlsafe(32), time.monotonic()
        with self._guard:
            self._tickets = {k: v for k, v in self._tickets.items() if v[0] > now}
            self._tickets[self.config.hash_token(ticket)] = (now + TICKET_SECONDS, session["id"], bool(session["two_factor"]), to)
        return ticket

    def use_ticket(self, ticket: str) -> tuple[str, bool, str] | None:
        with self._guard:
            found = self._tickets.pop(self.config.hash_token(ticket), None)
        return found[1:] if found and found[0] > time.monotonic() else None

    # Where to go afterwards.

    def allowed(self, to: str) -> bool:
        """Only this server's own addresses, so a link cannot lead elsewhere."""
        if len(to) > 4000 or re.search(r"[\x00-\x20\\]", to):
            return False
        try:
            url = urlsplit(to)
            host, port = url.hostname or "", url.port
        except ValueError:
            return False
        own = host == self.config.domain or host.endswith(f".{self.config.domain}")
        return url.scheme == "https" and own and port in (None, 443) and "@" not in url.netloc

    def target(self, to: str) -> tuple[str, str, str]:
        """The app a person is on the way to."""
        url = urlsplit(to)
        if f"https://{url.netloc}" == self.config.public_url and url.path == "/oidc/authorize":
            return next((a for a in self.addresses().values() if a[0] == "immich"), ("immich", "", "Immich"))
        return self.app_at(url.hostname or "")

    def picture(self, app: str) -> tuple[bytes, Look] | None:
        """The app's own logo and colours."""
        if app not in self._logos:
            urn = next((v[1] for v in self.addresses().values() if v[0] == app), "")
            image = self.config.runtipi.logo(urn) if urn else None
            if not image:
                return None
            self._logos[app] = (cut_out(image), LOOKS.get(app) or look_from_logo(image))
        return self._logos[app]


HARRBOR_LOGO = Path(__file__).with_name("harrbor.png")

STYLE = """
@font-face{font-family:Inter;src:local("Inter"),local("Inter Variable")}
*{box-sizing:border-box}
html{background:%(page)s;color-scheme:dark}
body{margin:0;min-height:100vh;min-height:100dvh;display:grid;place-items:center;padding:32px 24px;
 color:%(text)s;font:16px/1.5 Inter,"Segoe UI",Roboto,system-ui,sans-serif}
main{width:100%%;max-width:336px;text-align:center}
img{display:block;margin:0 auto;object-fit:contain;border-radius:17px}
h1{margin:24px 0 4px;font-size:26px;line-height:1.25;font-weight:650;letter-spacing:-.01em}
p{margin:0;color:%(soft)s}
form{margin-top:28px}
label{display:block;margin-bottom:8px;font-size:14px;font-weight:550}
input:not([type=hidden]):not(.name){width:100%%;height:50px;padding:0 15px;border-radius:12px;border:1px solid %(line)s;
 background:%(field)s;color:%(text)s;font:inherit;text-align:center}
input.code{font-size:21px;letter-spacing:.16em;text-indent:.16em;font-variant-numeric:tabular-nums}
.slots{--gap:8px;--slot:min(46px,calc((100cqw - 40px)/6));--step:calc(var(--slot) + var(--gap));
 position:relative;display:flex;justify-content:center;gap:var(--gap);overflow:clip}
form{container-type:inline-size}
.slots i{width:var(--slot);height:58px;border-radius:14px;border:1px solid %(line)s;background:%(field)s}
.slots i.now,.slots:not(.live):focus-within i{border:2px solid %(accent)s}
.slots input:not([type=hidden]):not(.name){position:absolute;top:0;left:calc(50%% - 3*var(--step) + var(--gap)/2);height:58px;
 width:calc(7*var(--step));padding:0 0 0 calc(var(--slot)/2 - .5ch);border:0;border-radius:0;background:none;text-align:left;outline:0;
 font-size:22px;font-weight:600;font-variant-numeric:tabular-nums;letter-spacing:calc(var(--step) - 1ch);
 clip-path:inset(0 calc(var(--step) + var(--gap)) 0 0);caret-color:transparent}
input:focus{outline:2px solid %(accent)s;outline-offset:1px;border-color:transparent}
button{width:100%%;height:50px;margin-top:16px;border:0;border-radius:12px;background:%(accent)s;color:%(on_accent)s;
 font:inherit;font-weight:650;cursor:pointer}
button:hover{filter:brightness(1.07)}
button:focus-visible{outline:2px solid %(text)s;outline-offset:2px}
.wrong{margin-top:10px;color:#FF9C94;font-size:14px}
button.other{height:44px;margin-top:8px;background:none;color:%(soft)s;font-size:14px;font-weight:500}
button.other:hover{color:%(text)s}
.name{position:absolute;width:1px;height:1px;opacity:0;pointer-events:none}
"""


# Six boxes over one field, so pasting and a phone's own code suggestion work.
# Works without the script as well; the button is still there.
SLOTS = """
const f=document.getElementById("code"),b=f.parentNode,s=[...b.querySelectorAll("i")];let sent=false;
b.classList.add("live");
function show(){const on=document.activeElement===f;s.forEach((e,i)=>e.classList.toggle("now",on&&i===Math.min(f.value.length,5)))}
f.removeAttribute("maxlength");
f.addEventListener("input",()=>{f.value=f.value.replace(/\\D/g,"").slice(0,6);show();
 if(f.value.length===6&&!sent){sent=true;f.form.requestSubmit()}});
for(const e of ["focus","blur"])f.addEventListener(e,show);
for(const e of ["select","click","keyup"])f.addEventListener(e,()=>f.setSelectionRange(6,6));
addEventListener("pageshow",()=>{sent=false;show()});
show();
"""


def render(name: str, look: Look, logo: str, *, to: str, step: str, challenge: str = "", wrong: str = "", status: int = 200, domain: str = "harrbor.com") -> HTMLResponse:
    nonce = secrets.token_urlsafe(16)
    style = STYLE % look.__dict__
    problem = f'<p class="wrong" role="alert" id="wrong">{escape(wrong)}</p>' if wrong else ""
    described = ' aria-invalid="true" aria-describedby="wrong"' if wrong else ""
    if step == "password":
        line = "Use your Harrbor password."
        body = (
            '<input class="name" name="username" value="harrbor" autocomplete="username" tabindex="-1" aria-hidden="true" readonly>'
            '<label for="password">Password</label>'
            f'<input id="password" name="password" type="password" autocomplete="current-password" autofocus required{described}>'
        )
        button, after = "Sign in", ""
    elif step == "code":
        line = "Enter the code from your authenticator app."
        body = (
            f'<input type="hidden" name="challenge" value="{escape(challenge)}">'
            '<label for="code">6-digit code</label>'
            f'<div class="slots">{"<i></i>" * 6}<input id="code" name="code" autocomplete="one-time-code" inputmode="numeric" '
            f'pattern="[0-9]{{6}}" title="6 digits" maxlength="6" autofocus required{described}></div>'
        )
        button = "Continue"
        after = '<button class="other" name="recovery" value="1" formnovalidate>Use a recovery code</button>'
    elif step == "recovery":
        # A step of its own: the keypad for codes has no letters.
        line = "Enter one of the recovery codes you saved. Each works once."
        body = (
            f'<input type="hidden" name="challenge" value="{escape(challenge)}"><input type="hidden" name="recovery" value="2">'
            '<label for="code">Recovery code</label>'
            f'<input class="code" id="code" name="code" autocomplete="off" autocapitalize="characters" spellcheck="false" maxlength="12" autofocus required{described}>'
        )
        button, after = "Continue", ""
    else:
        line, body, button, after = wrong, "", "", ""
        problem = ""
    form = (
        f'<form method="post" action="/sign-in"><input type="hidden" name="to" value="{escape(to)}">{body}{problem}'
        f'<button type="submit">{button}</button>{after}</form>'
        if button
        else ""
    )
    script = f'<script nonce="{nonce}">{SLOTS}</script>' if step == "code" else ""
    html = (
        '<!doctype html><html lang="en"><head><meta charset="utf-8">'
        '<meta name="viewport" content="width=device-width,initial-scale=1"><meta name="robots" content="noindex">'
        f'<meta name="theme-color" content="{look.page}"><title>Sign in to {escape(name)}</title>'
        f'<style nonce="{nonce}">{style}</style></head><body><main>{logo}<h1>Sign in to {escape(name)}</h1>'
        f"<p>{escape(line)}</p>{form}</main>{script}</body></html>"
    )
    return HTMLResponse(
        html,
        status_code=status,
        headers={
            **NO_STORE,
            # The last address is Immich's own phone app.
            "Content-Security-Policy": f"default-src 'none'; img-src 'self'; style-src 'nonce-{nonce}'; script-src 'nonce-{nonce}'; base-uri 'none'; "
            f"frame-ancestors 'none'; form-action 'self' https://{domain} https://*.{domain} app.immich:",
            "Referrer-Policy": "same-origin",
            "X-Content-Type-Options": "nosniff",
        },
    )


def create_sign_in_router(sign_in: SignIn, immich: Any | None = None) -> APIRouter:
    config = sign_in.config
    router = APIRouter()
    sign_in.prepare()

    def page(to: str, **kwargs: Any) -> HTMLResponse:
        app, _, name = sign_in.target(to)
        picture = sign_in.picture(app) if app else None
        look = picture[1] if picture else LOOKS.get(app, LOOKS["harrbor"])
        shown = quote(app) if picture else "harrbor"
        logo = f'<img src="/sign-in/logo/{shown}" alt="" width="72" height="72">'
        return render(name, look, logo, to=to, domain=config.domain, **kwargs)

    def checked(to: str) -> str:
        return to if sign_in.allowed(to) else f"https://{config.domain}/"

    def go(to: str) -> RedirectResponse:
        return RedirectResponse(to, status_code=303, headers={**NO_STORE, "Referrer-Policy": "no-referrer"})

    def new_challenge(device: str, session_id: str = "") -> str:
        challenge = f"ch_{secrets.token_hex(12)}"
        sign_in._query("DELETE FROM auth_challenges WHERE expires_at < ?", (time.time(),), write=True)
        sign_in._query(
            "INSERT INTO auth_challenges (id, device_name, expires_at) VALUES (?, ?, ?)",
            (hashlib.sha256(challenge.encode()).hexdigest(), json.dumps([device, session_id]), time.time() + 300),
            write=True,
        )
        return challenge

    @router.get("/sign-in/check")
    async def check(request: Request) -> Response:
        """Asked by Runtipi's router for every request to an app."""
        host = request.headers.get("x-forwarded-host", "")
        app = sign_in.app_at(host)[0]
        if sign_in.may_enter(sign_in.session(request), app):
            return Response(status_code=200)
        if request.headers.get("x-forwarded-method", "GET") not in ("GET", "HEAD"):
            return PlainTextResponse("Sign in first.", status_code=401, headers=NO_STORE)
        to = f"https://{host}{request.headers.get('x-forwarded-uri', '/')}"
        return RedirectResponse(f"{config.public_url}/sign-in?to={quote(to, safe='')}", status_code=302, headers=NO_STORE)

    @router.get("/sign-in/logo/{app}")
    def logo(app: str) -> Response:
        picture = (HARRBOR_LOGO.read_bytes(),) if app == "harrbor" else sign_in.picture(app)
        if picture is None:
            raise HTTPException(status_code=404, detail="No logo")
        return Response(picture[0], media_type="image/png", headers={"Cache-Control": "public, max-age=86400"})

    @router.get("/sign-in/enter")
    def enter(ticket: str, request: Request) -> Response:
        """The Harrbor app opens an app through here, already signed in."""
        found = sign_in.use_ticket(ticket)
        if found is None:
            return go(f"{config.public_url}/sign-in")
        parent, two_factor, to = found
        response = go(to)
        current = sign_in.session(request)
        if not current or current["parent"] != parent or bool(current["two_factor"]) != two_factor:
            sign_in.open_session(response, "Apps in Harrbor", two_factor, parent)
        return response

    @router.get("/sign-in")
    def show(request: Request, to: str = "") -> Response:
        to = checked(to)
        session = sign_in.session(request)
        if sign_in.may_enter(session, sign_in.target(to)[0]):
            return go(to)
        if session:
            return page(to, step="code", challenge=new_challenge("", session["id"]))
        return page(to, step="password")

    @router.post("/sign-in")
    def submit(
        request: Request,
        to: str = Form(default=""),
        password: str = Form(default=""),
        challenge: str = Form(default=""),
        code: str = Form(default=""),
        recovery: str = Form(default=""),
    ) -> Response:
        origin = request.headers.get("origin")
        if origin and origin != config.public_url:
            raise HTTPException(status_code=403, detail="Open the sign-in page again.")
        to, ip = checked(to), config.client_ip(request)
        app = sign_in.target(to)[0]
        step = ("recovery" if recovery else "code") if challenge else "password"
        if recovery == "1" and challenge:
            return page(to, step="recovery", challenge=challenge)
        try:
            config.rate_check(ip)
        except HTTPException:
            return page(to, step=step, challenge=challenge, wrong="Too many wrong tries. Wait a minute, then try again.", status=429)
        row = config.auth_row()

        if not challenge:
            if not row["password_hash"]:
                return page(to, step="none", wrong="Set a password in the Harrbor app first.", status=409)
            if len(password) > 1024 or not config.verify_password(password, row["password_hash"]):
                config.rate_fail(ip)
                return page(to, step="password", wrong="That password is not right.", status=401)
            device = browser_name(request.headers.get("user-agent", ""))
            if sign_in.two_factor_on() and sign_in.mode(app) == "both":
                return page(to, step="code", challenge=new_challenge(device))
            response = go(to)
            sign_in.open_session(response, device, False)
            config.log_event("auth", "INFO", f"Signed in to an app ({device}).")
            return response

        key = hashlib.sha256(challenge.encode()).hexdigest()
        rows = sign_in._query("SELECT device_name, expires_at FROM auth_challenges WHERE id = ?", (key,))
        if not rows or rows[0]["expires_at"] < time.time():
            return page(to, step="password", wrong="That took too long. Enter your password again.", status=401)
        if not config.check_code(row, code[:32]):
            config.rate_fail(ip)
            return page(to, step=step, challenge=challenge, wrong="That code is not right.", status=401)
        sign_in._query("DELETE FROM auth_challenges WHERE id = ?", (key,), write=True)
        device, session_id = json.loads(rows[0]["device_name"])
        response = go(to)
        if session_id:
            # Signed in with the password earlier; only the code was missing.
            current = sign_in.session(request)
            if not current or current["id"] != session_id:
                return page(to, step="password", wrong="Enter your password again.", status=401)
            sign_in.add_code(session_id)
        else:
            sign_in.open_session(response, device, True)
            config.log_event("auth", "INFO", f"Signed in to an app with a code ({device}).")
        return response

    # For the Harrbor app.

    @router.post("/api/v1/sign-in/ticket", dependencies=[Depends(config.require_auth)])
    def ticket(payload: dict[str, Any], authorization: str = Header(default="")) -> dict[str, Any]:
        to = str(payload.get("to") or "")
        if not sign_in.allowed(to):
            raise HTTPException(status_code=400, detail="That address does not belong to this server.")
        rows = sign_in._query(
            "SELECT id, two_factor FROM auth_sessions WHERE token_hash = ? AND revoked = 0 AND kind = 'app'",
            (config.hash_token(authorization.removeprefix("Bearer ").strip()),),
        )
        if not rows:
            raise HTTPException(status_code=409, detail="Sign in to Harrbor again.")
        return {"url": f"{config.public_url}/sign-in/enter?ticket={sign_in.make_ticket(rows[0], to)}"}

    def listing() -> dict[str, Any]:
        items = []
        for app in sign_in.refresh_addresses():
            urn, app_id = app["urn"], app["urn"].split(":")[0]
            if not (app.get("accessUrls") or {}).get("exposed"):
                continue
            item = {"app": app_id, "urn": urn, "name": app["name"], "mode": sign_in.mode(app_id), "choices": list(MODES)}
            if immich is not None and app_id == "immich":
                item.update(immich.state(), choices=[*MODES, "own"])
            elif not sign_in.protected(urn):
                # Installed without Harrbor's sign-in in front.
                item.update(mode="own", choices=["own"])
            items.append(item)
        items.append({"app": ALWAYS_BOTH, "urn": "", "name": "Runtipi", "mode": "both", "choices": ["both"]})
        return {"apps": items, "two_factor": sign_in.two_factor_on()}

    @router.get("/api/v1/sign-in/apps", dependencies=[Depends(config.require_auth)])
    def apps() -> dict[str, Any]:
        return listing()

    @router.put("/api/v1/sign-in/apps/{app}", dependencies=[Depends(config.require_auth)])
    def set_app(app: str, payload: dict[str, Any]) -> dict[str, Any]:
        item = next((i for i in listing()["apps"] if i["app"] == app), None)
        if item is None:
            raise HTTPException(status_code=404, detail="Unknown app.")
        mode = str(payload.get("mode") or item["mode"])
        if mode not in item["choices"]:
            raise HTTPException(status_code=400, detail="That choice is not available for this app.")
        if immich is not None and app == "immich":
            immich.change(mode, payload.get("own_password"))
        if mode in MODES:
            sign_in.set_mode(app, mode)
        config.log_event("auth", "INFO", f"Sign-in for {item['name']}: {mode}.")
        return listing()

    return router
