"""Opens every server app the way Harrbor does, from the public address.

    docker exec harrbor-api python check_live.py

Run after any change to Runtipi, the entrance or the sign-in. Changes nothing.
"""

import sys

import httpx

from app import _server_apps, sign_in
from server_apps import RuntipiClient, public_address


def main() -> int:
    bad = 0
    for app in RuntipiClient(_server_apps).call("list_apps").get("apps") or []:
        url = public_address(app)
        if not url or app["status"] != "running":
            continue
        try:
            answer = httpx.get(url, timeout=15, follow_redirects=True)
            ok = answer.status_code < 400 and sign_in.allowed(url)
            told = str(answer.status_code)
        except httpx.HTTPError as error:
            ok, told = False, type(error).__name__
        bad += not ok
        print("ok  " if ok else "FAIL", app["name"], url, told)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
