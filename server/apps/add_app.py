"""Adds one of the apps in this folder to Runtipi, or updates it.

Run inside harrbor-api, which has the access key:
  docker cp server/apps harrbor-api:/tmp/apps
  docker exec harrbor-api python /tmp/apps/add_app.py wealthfolio

Secret files are made once on the server by prepare_app.sh, never here.
"""

import json
import sys
import time
from pathlib import Path

sys.path.insert(0, "/app")
from server_apps import RuntipiClient, ServerAppsConfig, build_form  # noqa: E402

DOMAIN = "harrbor.com"


def main(name: str) -> None:
    folder = Path(__file__).resolve().parent / name
    client = RuntipiClient(ServerAppsConfig(None, None, Path("/data")))
    options = json.loads((folder / "install.json").read_text())
    urn = f"{name}:_user"
    compose = (folder / "docker-compose.yml").read_text()

    known = {a["urn"]: a for a in client.call("list_apps")["apps"]}
    if urn in known:
        client.call("update_custom_app", {"urn": urn, "config": compose})
    else:
        client.call("create_custom_app", {"name": name, "config": compose})
    client.call("update_app_metadata", {"urn": urn, "data": (folder / "description.md").read_text()})
    client.upload_logo(urn, (folder / "logo.jpg").read_bytes())

    if known.get(urn, {}).get("status", "missing") == "missing":
        info = client.call("get_app", {"urn": urn})["info"]
        form = build_form(info, {}, address=options["address"], domain=DOMAIN, protect=options["protect"])
        started = client.call("install_app", {"urn": urn, "form": form})
    else:
        started = client.call("restart_app", {"urn": urn})
    status = ""
    while status not in ("succeeded", "failed", "cancelled", "unknown"):
        time.sleep(3)
        task = client.call("get_operation", {"operationId": started["operationId"]})
        status = task["status"]
    print(status, task["message"])
    if status != "succeeded":
        raise SystemExit(1)


if __name__ == "__main__":
    main(sys.argv[1])
