"""Signing in to Immich with the Harrbor password.

Immich keeps accounts of its own and its phone app talks to it directly, so
nothing can stand in front of it. It supports OpenID Connect instead: Immich
asks Harrbor who the visitor is. Authlib runs the protocol; this file holds the
one client (Immich), the one person (the owner) and Immich's settings.
"""

from __future__ import annotations

import base64
import hashlib
import json
import os
import secrets
import threading
import time
from dataclasses import dataclass
from datetime import datetime
from pathlib import Path
from typing import Any
from urllib.parse import quote

import httpx
from authlib.oauth2 import OAuth2Error
from authlib.oauth2.rfc6749 import (
    AuthorizationServer,
    AuthorizationSessionMixin,
    ClientMixin,
    OAuth2Request,
)
from authlib.oauth2.rfc6749.grants import AuthorizationCodeGrant
from authlib.oauth2.rfc6749.requests import BasicOAuth2Payload
from authlib.oauth2.rfc6750 import BearerTokenGenerator
from authlib.oauth2.rfc7636 import CodeChallenge
from authlib.oidc.core import UserInfo
from authlib.oidc.core.grants import OpenIDCode
from fastapi import APIRouter, Depends, HTTPException, Request
from fastapi.responses import JSONResponse, RedirectResponse, Response
from joserfc.jwk import RSAKey

from sign_in import MODES, NO_STORE, SignIn

APP = "immich"
SCOPES = "openid email profile"
CODE_SECONDS = 60
TOKEN_SECONDS = 600


def write_private(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    temp = path.with_suffix(".new")
    fd = os.open(temp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        f.write(text)
    os.replace(temp, path)


@dataclass(frozen=True)
class Person:
    sub: str
    email: str
    name: str

    def get_user_id(self) -> str:
        return self.sub


@dataclass(frozen=True)
class ImmichClient(ClientMixin):
    client_id: str
    secret: str
    redirects: tuple[str, ...]

    def get_client_id(self) -> str:
        return self.client_id

    def get_default_redirect_uri(self) -> str | None:
        return None

    def get_allowed_scope(self, scope: str | None) -> str:
        return " ".join(s for s in (scope or "").split() if s in SCOPES.split())

    def check_redirect_uri(self, redirect_uri: str) -> bool:
        return redirect_uri in self.redirects

    def check_client_secret(self, client_secret: str) -> bool:
        return secrets.compare_digest(self.secret, client_secret)

    def check_endpoint_auth_method(self, method: str, endpoint: str) -> bool:
        return method in ("client_secret_post", "client_secret_basic")

    def check_response_type(self, response_type: str) -> bool:
        return response_type == "code"

    def check_grant_type(self, grant_type: str) -> bool:
        return grant_type == "authorization_code"


@dataclass(frozen=True)
class Code:
    person: Person
    redirect_uri: str
    scope: str
    nonce: str | None
    challenge: str | None
    method: str | None
    expires: float
    since: int | None = None

    # Names Authlib reads.
    @property
    def code_challenge(self) -> str | None:
        return self.challenge

    @property
    def code_challenge_method(self) -> str | None:
        return self.method

    def get_redirect_uri(self) -> str:
        return self.redirect_uri

    def get_scope(self) -> str:
        return self.scope

    def get_nonce(self) -> str | None:
        return self.nonce

    def get_auth_time(self) -> int | None:
        return self.since

    def get_acr(self) -> None:
        return None

    def get_amr(self) -> None:
        return None


@dataclass(frozen=True)
class Visit(AuthorizationSessionMixin):
    """Who is at the door, and when they typed their password."""

    person: Person | None
    since: float | None

    def get_user(self) -> Person | None:
        return self.person

    def get_interaction_time(self, request: OAuth2Request, interaction: str) -> float | None:
        return self.since if interaction == "login" else None


class ImmichSignIn(AuthorizationServer):
    """Harrbor as Immich's sign-in, and the switch for it in Immich."""

    def __init__(self, sign_in: SignIn, *, internal_url: str, transport: httpx.BaseTransport | None = None) -> None:
        super().__init__(scopes_supported=SCOPES.split())
        self.sign_in = sign_in
        self.issuer = sign_in.config.public_url
        self._folder = sign_in.config.data_dir
        self._http = httpx.Client(base_url=internal_url, transport=transport, timeout=httpx.Timeout(20.0, connect=4.0))
        self._guard = threading.Lock()
        self._codes: dict[str, Code] = {}
        self._tokens: dict[str, tuple[float, Person]] = {}
        self._key: RSAKey | None = None
        self._saved: dict[str, Any] | None = None
        self.register_token_generator(
            "default",
            BearerTokenGenerator(lambda **_: secrets.token_urlsafe(32), expires_generator=lambda *_: TOKEN_SECONDS),
        )
        outer = self

        class CodeGrant(AuthorizationCodeGrant):
            TOKEN_ENDPOINT_AUTH_METHODS = ["client_secret_post", "client_secret_basic"]

            def save_authorization_code(self, code: str, request: OAuth2Request) -> None:
                data = request.payload.data
                now = time.monotonic()
                with outer._guard:
                    outer._codes = {k: v for k, v in outer._codes.items() if v.expires > now}
                    outer._codes[outer._hash(code)] = Code(
                        request.user, request.payload.redirect_uri or "", request.scope or "", data.get("nonce"),
                        data.get("code_challenge"), data.get("code_challenge_method"), now + CODE_SECONDS,
                        int(request.auth_time) if getattr(request, "auth_time", None) else None,
                    )

            def query_authorization_code(self, code: str, client: ImmichClient) -> Code | None:
                # Taken out at once: a code works one time, right or wrong.
                with outer._guard:
                    found = outer._codes.pop(outer._hash(code), None)
                return found if found and found.expires > time.monotonic() else None

            def delete_authorization_code(self, authorization_code: Code) -> None:
                pass

            def revoke_authorization_code_tokens(self, code: str, client: ImmichClient) -> None:
                pass

            def authenticate_user(self, authorization_code: Code) -> Person:
                return authorization_code.person

        class Identity(OpenIDCode):
            def exists_nonce(self, nonce: str, request: OAuth2Request) -> bool:
                return False

            def generate_user_info(self, user: Person, scope: str, claims: Any = None) -> UserInfo:
                return outer.user_info(user)

            def get_client_claims(self, client: ImmichClient) -> dict[str, Any]:
                return {"iss": outer.issuer, "aud": client.client_id, "exp": int(time.time()) + TOKEN_SECONDS}

        class Proof(CodeChallenge):
            def is_code_challenge_required(self, request: OAuth2Request) -> bool:
                return True

        self.register_grant(CodeGrant, [Proof(), Identity()])

    # What is kept between restarts.

    def _hash(self, value: str) -> str:
        return self.sign_in.config.hash_token(value)

    @property
    def _file(self) -> Path:
        return self._folder / "immich_sign_in.json"

    def saved(self) -> dict[str, Any]:
        if self._saved is None:
            try:
                self._saved = json.loads(self._file.read_text(encoding="utf-8"))
            except (OSError, ValueError):
                self._saved = {}
        return self._saved

    def save(self, **changes: Any) -> None:
        self._saved = {**self.saved(), **changes}
        write_private(self._file, json.dumps(self._saved))

    def key(self) -> RSAKey:
        with self._guard:
            if self._key is None:
                path = self._folder / "sign_in_key.pem"
                if path.exists():
                    private = RSAKey.import_key(path.read_text(encoding="utf-8"))
                else:
                    private = RSAKey.generate_key(2048, private=True)
                    write_private(path, private.as_pem(private=True).decode())
                self._key = RSAKey.import_key(private.as_pem(private=True), {"use": "sig", "alg": "RS256", "kid": private.thumbprint()})
            return self._key

    def resolve_jwks(self) -> RSAKey:
        return self.key()

    def person(self) -> Person | None:
        s = self.saved()
        return Person(s["sub"], s["email"], s["name"]) if s.get("email") else None

    @staticmethod
    def user_info(person: Person) -> UserInfo:
        return UserInfo(sub=person.sub, email=person.email, email_verified=True, name=person.name)

    # Parts Authlib asks for.

    def query_client(self, client_id: str) -> ImmichClient | None:
        s = self.saved()
        if not s.get("secret") or client_id != APP:
            return None
        site = s["site"]
        return ImmichClient(APP, s["secret"], (
            f"{site}/auth/login", f"{site}/user-settings",
            "app.immich:///oauth-callback", f"{site}/api/oauth/mobile-redirect",
        ))

    def save_token(self, token: dict[str, Any], request: OAuth2Request) -> None:
        now = time.monotonic()
        with self._guard:
            self._tokens = {k: v for k, v in self._tokens.items() if v[0] > now}
            self._tokens[self._hash(token["access_token"])] = (now + TOKEN_SECONDS, request.user)
        self.save(worked=True)

    def person_with(self, token: str) -> Person | None:
        with self._guard:
            found = self._tokens.get(self._hash(token))
        return found[1] if found and found[0] > time.monotonic() else None

    def send_signal(self, name: str, *args: Any, **kwargs: Any) -> None:
        pass

    def create_oauth2_request(self, request: Any) -> OAuth2Request:
        return request

    def handle_response(self, status: int | None, body: Any, headers: Any) -> Response:
        out = JSONResponse(body, status_code=status or 200) if isinstance(body, dict) else Response(body or "", status_code=status or 200)
        for name, value in headers or []:
            # Python drops two of the slashes; the phone app is known by all three.
            if name.lower() == "location" and value.startswith("app.immich:/oauth-callback"):
                value = value.replace("app.immich:/", "app.immich:///", 1)
            out.headers[name] = value
        out.headers["Cache-Control"] = "no-store"
        return out

    # Immich's side.

    def own_session(self) -> str:
        """Signs in to Immich as the owner, for Harrbor's own Photos.

        The same sign-in as in a browser, without the browser: it only works
        while Harrbor is Immich's sign-in. Shows in Immich as "Harrbor Photos".
        """
        person = self.person() if self.saved().get("shared") else None
        if person is None:
            raise HTTPException(status_code=409, detail="Let Immich use Harrbor's sign-in first, in Settings > Apps.")
        back, state, proof = f"{self.saved()['site']}/auth/login", secrets.token_urlsafe(24), secrets.token_urlsafe(48)
        challenge = base64.urlsafe_b64encode(hashlib.sha256(proof.encode()).digest()).rstrip(b"=").decode()
        code = secrets.token_urlsafe(36)
        with self._guard:
            self._codes[self._hash(code)] = Code(person, back, SCOPES, None, challenge, "S256", time.monotonic() + CODE_SECONDS)
        try:
            answer = self._http.post(
                "/api/oauth/callback", headers={"user-agent": "Harrbor Photos"},
                json={"url": f"{back}?code={code}&state={state}", "state": state, "codeVerifier": proof},
            )
            answer.raise_for_status()
            return str(answer.json()["accessToken"])
        except httpx.HTTPStatusError:
            raise HTTPException(status_code=502, detail="Immich did not accept Harrbor's sign-in.")
        except (httpx.HTTPError, ValueError, KeyError):
            raise HTTPException(status_code=503, detail="Immich is not answering. It may be restarting.")

    def _immich(self, method: str, path: str, body: Any = None, key: str = "") -> dict[str, Any]:
        try:
            answer = self._http.request(method, path, json=body, headers={"x-api-key": key or self.saved().get("key", "")})
        except httpx.HTTPError:
            raise HTTPException(status_code=503, detail="Immich is not answering. It may be restarting.")
        if answer.status_code in (401, 403):
            raise HTTPException(status_code=409, detail="Immich did not accept this key. It needs user.read, systemConfig.read and systemConfig.update.")
        if answer.status_code >= 400:
            raise HTTPException(status_code=502, detail=f"Immich answered with an error ({answer.status_code}).")
        return answer.json()

    def state(self) -> dict[str, Any]:
        s = self.saved()
        shared = bool(s.get("key") and s.get("shared"))
        return {
            "connected": bool(s.get("key")),
            "mode": self.sign_in.mode(APP) if shared else "own",
            "own_password": bool(s.get("own_password", True)),
            "worked": bool(s.get("worked")),
        }

    def connect(self, key: str) -> None:
        if not 20 <= len(key) <= 200 or not key.isascii() or not key.isprintable():
            raise HTTPException(status_code=400, detail="That is not an Immich key.")
        me = self._immich("GET", "/api/users/me", key=key)
        config = self._immich("GET", "/api/system-config", key=key)
        if not me.get("isAdmin") or not me.get("email"):
            raise HTTPException(status_code=409, detail="Make the key while signed in as Immich's owner.")
        site = next((f"https://{host}" for host, v in self.sign_in.addresses().items() if v[0] == APP), "")
        if not site:
            raise HTTPException(status_code=409, detail="Immich has no address on this server.")
        s = self.saved()
        self.save(
            key=key, email=me["email"], name=me.get("name") or me["email"], site=site,
            sub=s.get("sub") or secrets.token_hex(16), secret=s.get("secret") or secrets.token_urlsafe(40),
            own_password=bool((config.get("passwordLogin") or {}).get("enabled", True)),
        )

    def disconnect(self) -> None:
        if self.saved().get("shared"):
            self.change("own", None)
        self.save(key="")

    def change(self, mode: str, own_password: Any) -> None:
        s = self.saved()
        if not s.get("key"):
            raise HTTPException(status_code=409, detail="Connect Immich first.")
        shared = mode in MODES
        own = True if not shared else bool(s.get("own_password", True) if own_password is None else own_password)
        if shared and not own and not (s.get("worked") and s.get("shared")):
            raise HTTPException(status_code=409, detail="Sign in to Immich with Harrbor once, then turn off its own password.")
        config = self._immich("GET", "/api/system-config")
        before = json.dumps(config, sort_keys=True)
        config["passwordLogin"]["enabled"] = own
        config["oauth"]["enabled"] = shared
        if shared:
            config["oauth"].update(
                issuerUrl=self.issuer, clientId=APP, clientSecret=s["secret"], scope=SCOPES,
                tokenEndpointAuthMethod="client_secret_post", signingAlgorithm="RS256", profileSigningAlgorithm="none",
                buttonText="Sign in with Harrbor", autoLaunch=True, autoRegister=False,
                mobileOverrideEnabled=False, mobileRedirectUri="",
            )
        if json.dumps(config, sort_keys=True) != before:
            self._immich("PUT", "/api/system-config", config)
        self.save(shared=shared, own_password=own)


class _Asked(OAuth2Request):
    @property
    def args(self) -> dict[str, str]:
        return dict(self.payload.data)

    @property
    def form(self) -> dict[str, str]:
        return dict(self.payload.data)


def _request(server: ImmichSignIn, request: Request, data: dict[str, str]) -> OAuth2Request:
    # The address as the visitor sees it, not the one behind the entrance.
    query = f"?{request.url.query}" if request.url.query else ""
    made = _Asked(request.method, f"{server.issuer}{request.url.path}{query}", headers=request.headers)
    made.payload = BasicOAuth2Payload(data)
    return made


def create_oidc_router(server: ImmichSignIn) -> APIRouter:
    sign_in = server.sign_in
    router = APIRouter()

    @router.get("/.well-known/openid-configuration")
    def discovery() -> dict[str, Any]:
        base = server.issuer
        return {
            "issuer": base,
            "authorization_endpoint": f"{base}/oidc/authorize",
            "token_endpoint": f"{base}/oidc/token",
            "userinfo_endpoint": f"{base}/oidc/userinfo",
            "jwks_uri": f"{base}/oidc/keys",
            "response_types_supported": ["code"],
            "grant_types_supported": ["authorization_code"],
            "subject_types_supported": ["public"],
            "id_token_signing_alg_values_supported": ["RS256"],
            "scopes_supported": SCOPES.split(),
            "token_endpoint_auth_methods_supported": ["client_secret_post", "client_secret_basic"],
            "code_challenge_methods_supported": ["S256"],
            "claims_supported": ["sub", "email", "email_verified", "name"],
        }

    @router.get("/oidc/keys")
    def keys() -> dict[str, Any]:
        return {"keys": [server.key().as_dict(private=False)]}

    @router.get("/oidc/authorize")
    def authorize(request: Request) -> Response:
        person = server.person() if server.saved().get("shared") else None
        if person is None:
            raise HTTPException(status_code=404, detail="Not found")
        session = sign_in.session(request)
        asked = _request(server, request, dict(request.query_params))
        user = person if sign_in.may_enter(session, APP) else None
        since = datetime.fromisoformat(session["created_at"]).timestamp() if user and session else None
        try:
            grant = server.get_consent_grant(asked, session=Visit(user, since))
            if user is None:
                here = f"{server.issuer}/oidc/authorize?{request.url.query}"
                return RedirectResponse(f"/sign-in?to={quote(here, safe='')}", status_code=302, headers=NO_STORE)
            return server.create_authorization_response(asked, grant_user=user, grant=grant)
        except OAuth2Error as error:
            return server.handle_error_response(asked, error)

    @router.post("/oidc/token")
    async def token(request: Request) -> Response:
        form = {k: v for k, v in (await request.form()).items() if isinstance(v, str)}
        return server.create_token_response(_request(server, request, form))

    @router.get("/oidc/userinfo")
    def userinfo(request: Request) -> dict[str, Any]:
        person = server.person_with(request.headers.get("authorization", "").removeprefix("Bearer ").strip())
        if person is None:
            raise HTTPException(status_code=401, detail="Unknown token")
        return dict(server.user_info(person))

    guarded = [Depends(sign_in.config.require_auth)]

    @router.put("/api/v1/sign-in/immich", dependencies=guarded)
    def connect(payload: dict[str, Any]) -> dict[str, Any]:
        sign_in.refresh_addresses()
        server.connect(str(payload.get("key") or "").strip())
        sign_in.config.log_event("auth", "INFO", "Connected Immich for the shared sign-in.")
        return server.state()

    @router.delete("/api/v1/sign-in/immich", dependencies=guarded)
    def disconnect() -> dict[str, Any]:
        server.disconnect()
        return server.state()

    return router
