"""One sign-in for the server apps, used the way a browser, the Harrbor app and
Immich use it."""

import base64
import hashlib
import io
import json
import os
import re
import sqlite3
import stat
import sys
import tempfile
import time
import unittest
from unittest import mock
from pathlib import Path
from urllib.parse import parse_qs, quote, urlsplit

import httpx
from fastapi import HTTPException
from fastapi.testclient import TestClient
from joserfc import jwt
from joserfc.jwk import KeySet
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
from test_api import _load_api  # noqa: E402

import sign_in as sign_in_module

_folder = tempfile.TemporaryDirectory()
app_module = _load_api(f"{_folder.name}/harrbor.db", _folder.name)

API = "https://api.harrbor.com"
OTHER = "https://wealthfolio.harrbor.com/library?sort=new&x=1"
PASSWORD = "correct horse battery"
SECRET = "JBSWY3DPEHPK3PXPJBSWY3DPEHPK3PXP"


def logo(colour="#FF8800", around="#FFFFFF"):
    img = Image.new("RGB", (100, 100), around)
    img.paste(Image.new("RGB", (60, 60), colour), (20, 20))
    out = io.BytesIO()
    img.save(out, "JPEG")
    return out.getvalue()


class FakeRuntipi:
    apps = [("wealthfolio:harrbor", "Wealthfolio", True), ("immich:migrated", "Immich", False), ("open:migrated", "Open", False)]

    # Runtipi adds the port it listens on behind our entrance.
    port = ":8543"

    def call(self, tool, args=None):
        if tool == "list_apps":
            return {"apps": [
                {"urn": u, "name": n, "status": "running", "accessUrls": {"exposed": f"https://{u.split(':')[0]}.harrbor.com{self.port}"}}
                for u, n, _ in self.apps]}
        return {"app": {"enableAuth": next(p for u, _, p in self.apps if u == args["urn"])}}

    def logo(self, urn):
        return logo()


class FakeImmich:
    """Immich's settings, and what it needs to change them."""

    def __init__(self):
        self.key, self.admin, self.down, self.writes = "k" * 43, True, False, 0
        self.config = {"passwordLogin": {"enabled": True}, "oauth": {"enabled": False, "storageLabelClaim": "keep"}, "smtp": {"x": 1}}

    def __call__(self, request):
        if self.down:
            raise httpx.ConnectError("refused")
        if request.headers["x-api-key"] != self.key:
            return httpx.Response(401, json={})
        if request.url.path == "/api/users/me":
            return httpx.Response(200, json={"email": "owner@example.com", "name": "Owner", "isAdmin": self.admin})
        if request.method == "PUT":
            self.config, self.writes = json.loads(request.content), self.writes + 1
        return httpx.Response(200, json=self.config)


class SignInTests(unittest.TestCase):
    def setUp(self):
        self.app, self.gate, self.oidc = app_module, app_module.sign_in, app_module.immich_sign_in
        token = mock.patch.dict(os.environ, {"HARRBOR_API_TOKEN": "master-token"})
        token.start()
        self.addCleanup(token.stop)
        app_module._login_attempts_by_ip.clear()
        conn = app_module._connect()
        for table in ("auth_sessions", "auth_challenges", "app_sign_in", "app_addresses", "auth_config"):
            conn.execute(f"DELETE FROM {table}")
        conn.execute(
            "INSERT INTO auth_config (id, password_hash, totp_secret, totp_enabled, recovery_codes_json, updated_at) VALUES (1, ?, ?, 1, ?, '')",
            (app_module._hash_password(PASSWORD), SECRET, json.dumps([app_module._hash_token("ABCD-EFGH")])),
        )
        conn.commit()
        conn.close()
        self.immich = FakeImmich()
        self.oidc._http = httpx.Client(base_url="http://immich", transport=httpx.MockTransport(self.immich))
        for name in ("immich_sign_in.json", "sign_in_key.pem"):
            (self.oidc._folder / name).unlink(missing_ok=True)
        self.oidc._saved = self.oidc._key = None
        object.__setattr__(self.gate.config, "runtipi", FakeRuntipi())
        self.gate.forget_cache()
        self.gate._modes = self.gate._addresses = None
        self.gate._logos.clear()
        self.gate.refresh_addresses()
        self.browser = self.new_browser()

    def new_browser(self):
        return TestClient(app_module.app, base_url=API, follow_redirects=False)

    def code(self):
        return app_module._totp_at(SECRET, int(time.time() // 30))

    def router(self, browser, address=OTHER, method="GET"):
        """What Runtipi's router asks before it opens an app."""
        url = urlsplit(address)
        return browser.get("/sign-in/check", headers={
            "x-forwarded-host": url.netloc, "x-forwarded-uri": url.path + (f"?{url.query}" if url.query else ""),
            "x-forwarded-method": method})

    def challenge(self, answer):
        return re.search(r'name="challenge" value="([^"]+)"', answer.text).group(1)

    def sign_in(self, browser, to=OTHER, code=None):
        first = browser.post("/sign-in", data={"to": to, "password": PASSWORD}, headers={"origin": API})
        if first.status_code == 303:
            return first
        return browser.post("/sign-in", data={"to": to, "challenge": self.challenge(first), "code": code or self.code()})

    def device(self, two_factor=True):
        sid, token = app_module._issue_session("My PC", two_factor=two_factor)
        return sid, {"Authorization": f"Bearer {token}"}

    # In a browser.

    def test_visitor_signs_in_and_lands_where_they_were_going(self):
        away = self.router(self.browser)
        self.assertEqual(away.status_code, 302)
        self.assertEqual(away.headers["location"], f"{API}/sign-in?to={quote(OTHER, safe='')}")
        page = self.browser.get(away.headers["location"])
        self.assertIn("Sign in to Wealthfolio", page.text)
        self.assertIn("/sign-in/logo/wealthfolio", page.text)
        self.assertIn(sign_in_module.LOOKS["wealthfolio"].page, page.text)
        self.assertIn("max-width:336px;text-align:center", page.text)
        done = self.sign_in(self.browser)
        self.assertEqual((done.status_code, done.headers["location"]), (303, OTHER))
        cookie = done.headers["set-cookie"].lower()
        for part in ("domain=harrbor.com", "secure", "httponly", "samesite=lax"):
            self.assertIn(part, cookie)
        self.assertEqual(self.router(self.browser).status_code, 200)
        self.assertEqual(self.browser.get(away.headers["location"]).headers["location"], OTHER)

    def test_wrong_password_and_wrong_code_open_nothing(self):
        wrong = self.browser.post("/sign-in", data={"to": OTHER, "password": "nope"})
        self.assertEqual(wrong.status_code, 401)
        self.assertIn("That password is not right.", wrong.text)
        wrong = self.sign_in(self.browser, code="000000" if self.code() != "000000" else "111111")
        self.assertEqual(wrong.status_code, 401)
        self.assertIn("That code is not right.", wrong.text)
        self.assertEqual(self.router(self.browser).status_code, 302)

    def test_password_alone_is_not_enough_before_the_code(self):
        first = self.browser.post("/sign-in", data={"to": OTHER, "password": PASSWORD})
        self.assertNotIn("set-cookie", first.headers)
        self.assertEqual(self.router(self.browser).status_code, 302)

    def test_challenge_cannot_be_made_up_or_used_twice(self):
        made_up = self.browser.post("/sign-in", data={"to": OTHER, "challenge": "ch_x", "code": self.code()})
        self.assertEqual(made_up.status_code, 401)
        first = self.browser.post("/sign-in", data={"to": OTHER, "password": PASSWORD})
        data = {"to": OTHER, "challenge": self.challenge(first), "code": self.code()}
        self.assertEqual(self.browser.post("/sign-in", data=data).status_code, 303)
        self.assertEqual(self.new_browser().post("/sign-in", data=data).status_code, 401)

    def test_code_is_asked_in_six_slots(self):
        first = self.browser.post("/sign-in", data={"to": OTHER, "password": PASSWORD})
        self.assertEqual(first.text.count("<i></i>"), 6)
        self.assertIn('autocomplete="one-time-code"', first.text)
        # Only the page's own script may run.
        nonce = re.search(r'<script nonce="([^"]+)"', first.text).group(1)
        self.assertIn(f"script-src 'nonce-{nonce}'", first.headers["content-security-policy"])
        self.assertNotIn("<script", self.browser.get("/sign-in", params={"to": OTHER}).text)

    def test_recovery_code_has_its_own_step_with_letters(self):
        first = self.browser.post("/sign-in", data={"to": OTHER, "password": PASSWORD})
        data = {"to": OTHER, "challenge": self.challenge(first), "code": ""}
        step = self.browser.post("/sign-in", data={**data, "recovery": "1"})
        self.assertIn("Recovery code", step.text)
        self.assertNotIn("inputmode", step.text)
        wrong = self.browser.post("/sign-in", data={**data, "recovery": "2", "code": "ZZZZ-ZZZZ"})
        self.assertIn("Recovery code", wrong.text)
        self.assertEqual(self.browser.post("/sign-in", data={**data, "recovery": "2", "code": "ABCD-EFGH"}).status_code, 303)

    def test_recovery_code_works_once(self):
        self.assertEqual(self.sign_in(self.browser, code="abcd efgh").status_code, 303)
        self.assertEqual(self.sign_in(self.new_browser(), code="ABCD-EFGH").status_code, 401)

    def test_repeated_wrong_passwords_are_stopped(self):
        for _ in range(10):
            self.browser.post("/sign-in", data={"to": OTHER, "password": "nope"})
        blocked = self.browser.post("/sign-in", data={"to": OTHER, "password": PASSWORD})
        self.assertEqual(blocked.status_code, 429)
        self.assertIn("Wait a minute", blocked.text)

    def test_links_never_lead_to_another_site(self):
        for bad in ("https://evil.com/", "http://wealthfolio.harrbor.com/", "https://harrbor.com.evil.com/", "https://evilharrbor.com/",
                    "https://harrbor.com@evil.com/", "https://wealthfolio.harrbor.com:8443/", "javascript:alert(1)", "//evil.com",
                    "https://evil.com\\@harrbor.com/", "https://harrbor.com\n.evil.com/", "https://harrbor.com:x/", ""):
            with self.subTest(bad):
                self.assertFalse(self.gate.allowed(bad))
        self.sign_in(self.browser)
        self.assertEqual(self.browser.get("/sign-in", params={"to": "https://evil.com/"}).headers["location"], "https://harrbor.com/")

    def test_address_is_never_run_as_part_of_the_page(self):
        page = self.browser.get("/sign-in", params={"to": 'https://wealthfolio.harrbor.com/"><script>x</script>'})
        self.assertNotIn("<script", page.text)
        self.assertIn("default-src 'none'", page.headers["content-security-policy"])
        self.assertIn("frame-ancestors 'none'", page.headers["content-security-policy"])
        self.assertEqual(page.headers["cache-control"], "no-store")

    def test_other_sites_cannot_send_the_form(self):
        answer = self.browser.post("/sign-in", data={"to": OTHER, "password": PASSWORD}, headers={"origin": "https://evil.com"})
        self.assertEqual(answer.status_code, 403)

    def test_sending_data_without_a_session_is_refused_not_redirected(self):
        self.assertEqual(self.router(self.browser, method="POST").status_code, 401)

    # Which app needs what.

    def test_password_only_applies_at_once_and_only_to_that_app(self):
        _, auth = self.device()
        answer = self.browser.put("/api/v1/sign-in/apps/wealthfolio", json={"mode": "password"}, headers=auth)
        self.assertEqual({a["app"]: a["mode"] for a in answer.json()["apps"]}["wealthfolio"], "password")
        done = self.sign_in(self.browser)
        self.assertEqual((done.status_code, done.headers["location"]), (303, OTHER))
        self.assertEqual(self.router(self.browser).status_code, 200)
        # Runtipi and anything unknown still want the code, and only the code.
        for strict in ("https://runtipi.harrbor.com/", "https://harrbor.com/", "https://unknown.harrbor.com/"):
            away = self.router(self.browser, strict)
            self.assertEqual(away.status_code, 302, strict)
            page = self.browser.get(away.headers["location"])
            self.assertIn("6-digit code", page.text)
            self.assertNotIn('name="password"', page.text)
        done = self.browser.post("/sign-in", data={"to": strict, "challenge": self.challenge(page), "code": self.code()})
        self.assertEqual(done.status_code, 303)
        self.assertEqual(self.router(self.browser, strict).status_code, 200)
        # Back to both: a browser with only the password is asked again.
        other = self.new_browser()
        self.sign_in(other)
        self.browser.put("/api/v1/sign-in/apps/wealthfolio", json={"mode": "both"}, headers=auth)
        self.assertEqual(self.router(other).status_code, 302)
        self.assertEqual(self.router(self.browser).status_code, 200)

    def test_code_step_belongs_to_the_browser_that_asked(self):
        self.gate.set_mode("wealthfolio", "password")
        self.sign_in(self.browser)
        page = self.browser.get("/sign-in", params={"to": "https://harrbor.com/"})
        stolen = self.new_browser().post("/sign-in", data={"to": "https://harrbor.com/", "challenge": self.challenge(page), "code": self.code()})
        self.assertEqual(stolen.status_code, 401)

    def test_choices(self):
        _, auth = self.device()
        apps = {a["app"]: a for a in self.browser.get("/api/v1/sign-in/apps", headers=auth).json()["apps"]}
        self.assertEqual(apps["wealthfolio"]["choices"], ["both", "password"])
        self.assertEqual(apps["runtipi"]["choices"], ["both"])
        self.assertEqual(apps["open"]["choices"], ["own"])
        self.assertEqual((apps["immich"]["mode"], apps["immich"]["connected"]), ("own", False))
        for app, mode, status in (("wealthfolio", "none", 400), ("runtipi", "password", 400), ("nope", "both", 404), ("immich", "both", 409)):
            self.assertEqual(self.browser.put(f"/api/v1/sign-in/apps/{app}", json={"mode": mode}, headers=auth).status_code, status, app)

    def test_codes_off_means_password_everywhere(self):
        _, auth = self.device()
        for body in ({"password": PASSWORD}, {"password": PASSWORD, "code": "12"}, {"password": "x", "code": self.code()}):
            self.assertEqual(self.browser.post("/api/v1/auth/2fa/disable", json=body, headers=auth).status_code, 400)
        self.assertTrue(self.gate.two_factor_on())
        self.assertEqual(self.browser.post("/api/v1/auth/2fa/disable", json={"password": PASSWORD, "code": self.code()}, headers=auth).status_code, 200)
        self.assertEqual(self.sign_in(self.browser, "https://harrbor.com/").status_code, 303)
        self.assertEqual(self.router(self.browser, "https://harrbor.com/").status_code, 200)

    # From the Harrbor app.

    def open_from_harrbor(self, browser, auth, to=OTHER):
        return browser.get(browser.post("/api/v1/sign-in/ticket", json={"to": to}, headers=auth).json()["url"])

    def test_harrbor_opens_apps_without_asking(self):
        sid, auth = self.device()
        link = self.browser.post("/api/v1/sign-in/ticket", json={"to": OTHER}, headers=auth).json()["url"]
        self.assertEqual(self.browser.get(link).headers["location"], OTHER)
        self.assertEqual(self.router(self.browser).status_code, 200)
        # The link worked once.
        thief = self.new_browser()
        self.assertEqual(thief.get(link).headers["location"], f"{API}/sign-in")
        self.assertEqual(self.router(thief).status_code, 302)
        # Opening more apps does not pile up sessions, and the list shows one device.
        for _ in range(3):
            self.open_from_harrbor(self.browser, auth)
        conn = app_module._connect()
        self.assertEqual(conn.execute("SELECT COUNT(*) FROM auth_sessions WHERE kind = 'web'").fetchone()[0], 1)
        conn.close()
        self.assertEqual([s["id"] for s in self.browser.get("/api/v1/auth/sessions", headers=auth).json()["sessions"]], [sid])

    def test_removing_the_device_closes_its_apps_at_once(self):
        sid, auth = self.device()
        _, other = self.device()
        self.open_from_harrbor(self.browser, auth)
        self.assertEqual(self.router(self.browser).status_code, 200)
        self.browser.delete(f"/api/v1/auth/sessions/{sid}", headers=other)
        self.assertEqual(self.router(self.browser).status_code, 302)

    def test_tickets_need_harrbor_and_stay_on_this_server(self):
        _, auth = self.device()
        self.assertEqual(self.browser.post("/api/v1/sign-in/ticket", json={"to": OTHER}).status_code, 401)
        self.assertEqual(self.browser.post("/api/v1/sign-in/ticket", json={"to": "https://evil.com"}, headers=auth).status_code, 400)
        with mock.patch.object(sign_in_module, "TICKET_SECONDS", -1):
            old = self.browser.post("/api/v1/sign-in/ticket", json={"to": OTHER}, headers=auth).json()["url"]
        self.assertEqual(self.browser.get(old).headers["location"], f"{API}/sign-in")

    def test_browser_session_is_no_key_to_harrbor(self):
        self.sign_in(self.browser)
        token = self.browser.cookies.get(sign_in_module.COOKIE)
        self.assertTrue(token.startswith("hbw_"))
        for value in (token, token.replace("hbw_", "hbr_")):
            self.assertEqual(self.new_browser().get("/api/v1/auth/sessions", headers={"Authorization": f"Bearer {value}"}).status_code, 401)

    def test_new_password_ends_browser_sessions_not_devices(self):
        _, auth = self.device()
        self.sign_in(self.browser)
        inside = self.new_browser()
        self.open_from_harrbor(inside, auth)
        self.browser.post("/api/v1/auth/password", json={"current_password": PASSWORD, "new_password": "another good one"}, headers=auth)
        self.assertEqual(self.router(self.browser).status_code, 302)
        self.assertEqual(self.router(inside).status_code, 200)

    def test_unused_session_ends(self):
        self.sign_in(self.browser)
        conn = app_module._connect()
        conn.execute("UPDATE auth_sessions SET last_used_at = '2020-01-01T00:00:00+00:00'")
        conn.commit()
        conn.close()
        self.gate.forget_cache()
        self.assertEqual(self.router(self.browser).status_code, 302)

    def test_check_is_quick(self):
        self.sign_in(self.browser)
        self.router(self.browser)
        with mock.patch.object(self.gate, "_query", side_effect=AssertionError("asked the database")):
            for _ in range(50):
                self.assertEqual(self.router(self.browser).status_code, 200)

    # Pictures.

    def test_logo_loses_its_white_square(self):
        with Image.open(io.BytesIO(sign_in_module.cut_out(logo()))) as img:
            self.assertEqual(img.mode, "RGBA")
            # Nothing of the white is left at its edges.
            self.assertLess(img.getpixel((img.width // 2, 2))[2], 90)
            self.assertEqual(img.getpixel((img.width // 2, img.height // 2))[3], 255)
        with Image.open(io.BytesIO(sign_in_module.cut_out(logo(around="#101018")))) as img:
            self.assertEqual(img.size, (192, 192))
        self.assertEqual(self.browser.get("/sign-in/logo/wealthfolio").headers["content-type"], "image/png")
        self.assertEqual(self.browser.get("/sign-in/logo/harrbor").status_code, 200)
        self.assertEqual(self.browser.get("/sign-in/logo/nope").status_code, 404)

    def test_text_is_readable_in_every_look(self):
        def light(c):
            v = [int(c[i:i + 2], 16) / 255 for i in (1, 3, 5)]
            v = [x / 12.92 if x <= 0.03928 else ((x + 0.055) / 1.055) ** 2.4 for x in v]
            return 0.2126 * v[0] + 0.7152 * v[1] + 0.0722 * v[2]

        def contrast(a, b):
            hi, lo = sorted((light(a), light(b)), reverse=True)
            return (hi + 0.05) / (lo + 0.05)

        looks = dict(sign_in_module.LOOKS)
        for colour in ("#FF0000", "#00AA00", "#0000FF", "#FFEE00", "#808080", "#00FFFF", "#AA00AA"):
            looks[colour] = sign_in_module.look_from_logo(logo(colour))
        for name, look in looks.items():
            with self.subTest(name):
                self.assertGreaterEqual(contrast(look.text, look.page), 7)
                self.assertGreaterEqual(contrast(look.soft, look.page), 4.5)
                self.assertGreaterEqual(contrast("#FF9C94", look.page), 4.5)
                self.assertGreaterEqual(contrast(look.on_accent, look.accent), 4.5)

    # Immich.

    def connect_immich(self, mode="both"):
        _, auth = self.device()
        self.assertEqual(self.browser.put("/api/v1/sign-in/immich", json={"key": self.immich.key}, headers=auth).status_code, 200)
        answer = self.browser.put("/api/v1/sign-in/apps/immich", json={"mode": mode}, headers=auth)
        self.assertEqual(answer.status_code, 200, answer.text)
        return auth

    def ask(self, redirect="https://immich.harrbor.com/auth/login", verifier="v" * 50, **changes):
        challenge = base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest()).decode().rstrip("=")
        return {"client_id": "immich", "response_type": "code", "redirect_uri": redirect, "scope": "openid email profile",
                "state": "s1", "code_challenge": challenge, "code_challenge_method": "S256", **changes}

    def swap(self, code, redirect="https://immich.harrbor.com/auth/login", verifier="v" * 50, **changes):
        data = {"grant_type": "authorization_code", "code": code, "redirect_uri": redirect, "code_verifier": verifier,
                "client_id": "immich", "client_secret": self.immich.config["oauth"]["clientSecret"], **changes}
        return self.new_browser().post("/oidc/token", data=data)

    def returned(self, answer):
        self.assertIn(answer.status_code, (302, 303), answer.text)
        return {k: v[0] for k, v in parse_qs(urlsplit(answer.headers["location"]).query).items()}

    def test_immich_is_set_up_and_its_other_settings_stay(self):
        self.connect_immich()
        oauth = self.immich.config["oauth"]
        self.assertEqual((oauth["issuerUrl"], oauth["autoRegister"], oauth["storageLabelClaim"]), (API, False, "keep"))
        self.assertEqual(self.immich.config["smtp"], {"x": 1})
        self.assertTrue(self.immich.config["passwordLogin"]["enabled"], "its own password stays until the new way worked")
        for name in ("immich_sign_in.json", "sign_in_key.pem"):
            path = self.oidc._folder / name
            if path.exists():
                self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o600)

    def test_immich_signs_in_on_the_web_and_on_the_phone(self):
        self.connect_immich()
        for redirect in ("https://immich.harrbor.com/auth/login", "app.immich:///oauth-callback"):
            with self.subTest(redirect):
                browser = self.new_browser()
                away = browser.get("/oidc/authorize", params=self.ask(redirect))
                self.assertEqual(away.status_code, 302)
                page = browser.get(away.headers["location"])
                self.assertIn("Sign in to Immich", page.text)
                to = self.returned(away)["to"]
                back = self.sign_in(browser, to)
                self.assertEqual(back.headers["location"], to)
                answer = browser.get(back.headers["location"])
                self.assertTrue(answer.headers["location"].startswith(f"{redirect}?"), answer.headers["location"])
                got = self.returned(answer)
                self.assertEqual(got["state"], "s1")
                token = self.swap(got["code"], redirect).json()
                keys = KeySet.import_key_set(browser.get("/oidc/keys").json())
                self.assertNotIn("d", browser.get("/oidc/keys").json()["keys"][0])
                claims = jwt.decode(token["id_token"], keys, algorithms=["RS256"]).claims
                self.assertEqual((claims["iss"], claims["aud"], claims["email"]), (API, "immich", "owner@example.com"))
                self.assertLess(claims["exp"] - time.time(), 700)
                me = browser.get("/oidc/userinfo", headers={"Authorization": f"Bearer {token['access_token']}"}).json()
                self.assertEqual(me["sub"], claims["sub"])
                self.assertEqual(self.swap(got["code"], redirect).status_code, 400, "a code works once")
        self.assertEqual(self.browser.get("/oidc/userinfo").status_code, 401)

    def test_photos_signs_in_to_immich_by_itself(self):
        with self.assertRaises(HTTPException):
            self.oidc.own_session()
        self.connect_immich()

        def callback(request):
            asked = json.loads(request.content)
            got = {k: v[0] for k, v in parse_qs(urlsplit(asked["url"]).query).items()}
            self.assertEqual(got["state"], asked["state"])
            answer = self.swap(got["code"], verifier=asked["codeVerifier"])
            self.assertEqual(self.swap(got["code"], verifier=asked["codeVerifier"]).status_code, 400, "a code works once")
            return httpx.Response(201 if answer.status_code == 200 else 400, json={"accessToken": "session"})

        self.oidc._http = httpx.Client(base_url="http://immich", transport=httpx.MockTransport(callback))
        self.assertEqual(self.oidc.own_session(), "session")

    def test_immich_refuses_everything_that_does_not_match(self):
        self.connect_immich()
        self.sign_in(self.browser, "https://harrbor.com/")
        for wrong in ({"redirect_uri": "https://evil.com/auth/login"}, {"redirect_uri": "https://immich.harrbor.com/auth/login/../x"}, {"client_id": "other"}):
            answer = self.browser.get("/oidc/authorize", params=self.ask(**wrong))
            self.assertNotIn("code=", answer.headers.get("location", ""), wrong)
            self.assertGreaterEqual(answer.status_code, 400)
        no_proof = {k: v for k, v in self.ask().items() if not k.startswith("code_challenge")}
        self.assertNotIn("code=", self.browser.get("/oidc/authorize", params=no_proof).headers.get("location", ""))
        for wrong in ({"verifier": "w" * 50}, {"client_secret": "x"}, {"redirect": "app.immich:///oauth-callback"}):
            code = self.returned(self.browser.get("/oidc/authorize", params=self.ask()))["code"]
            self.assertIn(self.swap(code, **wrong).status_code, (400, 401), wrong)

    def test_immich_wants_the_code_too_unless_it_is_password_only(self):
        auth = self.connect_immich()
        self.gate.set_mode("wealthfolio", "password")
        self.sign_in(self.browser)
        self.assertIn("/sign-in", self.browser.get("/oidc/authorize", params=self.ask()).headers["location"])
        self.browser.put("/api/v1/sign-in/apps/immich", json={"mode": "password"}, headers=auth)
        self.assertIn("code=", self.browser.get("/oidc/authorize", params=self.ask()).headers["location"])

    def test_immichs_own_password_goes_only_after_the_shared_one_worked(self):
        auth = self.connect_immich()
        off = {"mode": "both", "own_password": False}
        self.assertEqual(self.browser.put("/api/v1/sign-in/apps/immich", json=off, headers=auth).status_code, 409)
        self.assertTrue(self.immich.config["passwordLogin"]["enabled"])
        self.sign_in(self.browser, "https://harrbor.com/")
        self.swap(self.returned(self.browser.get("/oidc/authorize", params=self.ask()))["code"])
        self.assertEqual(self.browser.put("/api/v1/sign-in/apps/immich", json=off, headers=auth).status_code, 200)
        self.assertFalse(self.immich.config["passwordLogin"]["enabled"])
        self.browser.put("/api/v1/sign-in/apps/immich", json={"mode": "own"}, headers=auth)
        self.assertTrue(self.immich.config["passwordLogin"]["enabled"])
        self.assertFalse(self.immich.config["oauth"]["enabled"])
        self.assertEqual(self.browser.get("/oidc/authorize", params=self.ask()).status_code, 404)

    def test_immich_key_problems_are_explained(self):
        _, auth = self.device()
        put = lambda key: self.browser.put("/api/v1/sign-in/immich", json={"key": key}, headers=auth)  # noqa: E731
        self.assertEqual(put("short").status_code, 400)
        self.assertEqual(put("z" * 43).status_code, 409)
        self.immich.admin = False
        self.assertEqual(put(self.immich.key).status_code, 409)
        self.immich.down = True
        self.assertEqual(put(self.immich.key).status_code, 503)
        self.assertFalse(self.oidc.state()["connected"])
        self.assertNotIn(self.immich.key, self.browser.get("/api/v1/sign-in/apps", headers=auth).text)


class OldDatabaseTests(unittest.TestCase):
    def test_devices_from_before_stay_signed_in(self):
        with tempfile.TemporaryDirectory() as folder, mock.patch.object(app_module, "DB_FILE", Path(folder) / "old.db"):
            conn = sqlite3.connect(Path(folder) / "old.db")
            conn.executescript(
                "CREATE TABLE auth_config (id INTEGER PRIMARY KEY, password_hash TEXT NOT NULL DEFAULT '', totp_secret TEXT NOT NULL DEFAULT '',"
                "pending_totp_secret TEXT NOT NULL DEFAULT '', totp_enabled INTEGER NOT NULL DEFAULT 0, recovery_codes_json TEXT NOT NULL DEFAULT '[]', updated_at TEXT NOT NULL);"
                "INSERT INTO auth_config VALUES (1, 'x', 'y', '', 1, '[]', '');"
                "CREATE TABLE auth_sessions (id TEXT PRIMARY KEY, token_hash TEXT UNIQUE NOT NULL, device_name TEXT NOT NULL, created_at TEXT NOT NULL, last_used_at TEXT NOT NULL, revoked INTEGER NOT NULL DEFAULT 0);"
            )
            conn.execute("INSERT INTO auth_sessions VALUES ('s', ?, 'PC', '', '', 0)", (app_module._hash_token("hbr_old"),))
            conn.commit()
            conn.close()
            app_module.init_db()
            app_module.init_db()
            self.assertTrue(app_module._is_valid_session_token("hbr_old"))
            conn = app_module._connect()
            self.assertEqual(tuple(conn.execute("SELECT kind, parent, two_factor FROM auth_sessions").fetchone()), ("app", "", 1))
            conn.close()


if __name__ == "__main__":
    unittest.main()
