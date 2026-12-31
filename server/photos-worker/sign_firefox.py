#!/usr/bin/env python3
"""Has Mozilla sign the browser extension for Firefox (.github/workflows/photos-worker.yml).

    python3 sign_firefox.py          (reads AMO_JWT_ISSUER, AMO_JWT_SECRET)

The signed file is kept in extension-signed/, so this only does something after
the extension has got a new version. It is signed as unlisted: not in Mozilla's
public list, and without a wait for a review. Without the two secrets the file
stays as it is, and Firefox keeps getting that one.
The extension inside has empty settings, because a signed file cannot change:
it is connected with the code from Harrbor.
"""
import base64
import hashlib
import hmac
import io
import json
import os
import subprocess
import sys
import tempfile
import time
import urllib.request
import zipfile

ROOT = os.path.dirname(os.path.abspath(__file__))
EXT = os.path.join(ROOT, "extension")
OUT = os.path.join(ROOT, "extension-signed", "harrbor-photos-firefox.xpi")
AMO = os.environ.get("AMO_URL", "https://addons.mozilla.org")


def log(m):
    print("firefox-sign: " + m, flush=True)


def manifest():
    with open(os.path.join(EXT, "manifest.json")) as f:
        return json.load(f)


def source_dir(tmp):
    """The extension as Mozilla gets it: everything in extension/, settings empty."""
    d = os.path.join(tmp, "src")
    for root, dirs, files in os.walk(EXT):
        for n in files:
            if n.startswith("."):
                continue
            src = os.path.join(root, n)
            dst = os.path.join(d, os.path.relpath(src, EXT))
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            with open(src, "rb") as a, open(dst, "wb") as b:
                b.write(a.read())
    with open(os.path.join(d, "config.json"), "w") as f:
        f.write("{}\n")
    return d


def jwt(issuer, secret):
    """The token Mozilla's API wants: HS256, valid for a minute."""
    def b64(b):
        return base64.urlsafe_b64encode(b).rstrip(b"=").decode()
    now = int(time.time())
    head = b64(json.dumps({"alg": "HS256", "typ": "JWT"}).encode())
    body = b64(json.dumps({"iss": issuer, "jti": os.urandom(8).hex(), "iat": now, "exp": now + 60}).encode())
    sig = b64(hmac.new(secret.encode(), (head + "." + body).encode(), hashlib.sha256).digest())
    return head + "." + body + "." + sig


def from_mozilla(issuer, secret, guid, version):
    """A version Mozilla signed before: its file, or None."""
    url = "%s/api/v5/addons/addon/%s/versions/v%s/" % (AMO, guid, version)
    try:
        req = urllib.request.Request(url, headers={"Authorization": "JWT " + jwt(issuer, secret)})
        v = json.load(urllib.request.urlopen(req, timeout=30))
        f = v.get("file") or {}
        if f.get("status") != "public" or not f.get("url"):
            return None
        req = urllib.request.Request(f["url"], headers={"Authorization": "JWT " + jwt(issuer, secret)})
        return urllib.request.urlopen(req, timeout=120).read()
    except Exception as e:
        log("not on Mozilla yet (%s)" % e)
        return None


def is_signed(data):
    """A Mozilla-signed add-on carries META-INF signature files and the same extension inside."""
    try:
        z = zipfile.ZipFile(io.BytesIO(data))
        names = z.namelist()
        return any(n.startswith("META-INF/") for n in names) and \
            json.loads(z.read("manifest.json"))["version"] == manifest()["version"]
    except Exception:
        return False


def kept():
    try:
        with open(OUT, "rb") as f:
            return f.read()
    except OSError:
        return b""


def main():
    m = manifest()
    version, guid = m["version"], m["browser_specific_settings"]["gecko"]["id"]
    if is_signed(kept()):
        log("%s is signed already" % version)
        return 0
    issuer, secret = os.environ.get("AMO_JWT_ISSUER", "").strip(), os.environ.get("AMO_JWT_SECRET", "").strip()
    if not issuer or not secret:
        log("AMO_JWT_ISSUER and AMO_JWT_SECRET are not set, so %s is not signed. Firefox keeps the copy from before." % version)
        return 0
    with tempfile.TemporaryDirectory() as tmp:
        art = os.path.join(tmp, "artifacts")
        log("asking Mozilla to sign %s" % version)
        p = subprocess.run(["npx", "--yes", "web-ext@8", "sign", "--source-dir", source_dir(tmp), "--artifacts-dir", art,
                            "--channel", "unlisted", "--api-key", issuer, "--api-secret", secret,
                            "--approval-timeout", "900000"], capture_output=True, text=True)
        print(p.stdout[-3000:], p.stderr[-3000:], sep="\n")
        got = [f for f in os.listdir(art) if f.endswith(".xpi")] if os.path.isdir(art) else []
        if got:
            with open(os.path.join(art, got[0]), "rb") as f:
                data = f.read()
        else:  # signed before, by a run that stopped halfway
            data = from_mozilla(issuer, secret, guid, version)
        if not data or not is_signed(data):
            log("could not get a signed copy of %s" % version)
            return 1
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, "wb") as f:
        f.write(data)
    log("wrote the signed %s (%d bytes)" % (version, len(data)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
