"""Harrbor's own app store: pinned, private and signed in."""

import json
import re
import time
from pathlib import Path

APPS = Path(__file__).resolve().parent.parent / "server/app-store/apps"

folders = [p for p in APPS.iterdir() if p.is_dir()]
assert folders, "no apps found"
for folder in folders:
    info = json.loads((folder / "config.json").read_text(encoding="utf-8"))
    compose = (folder / "docker-compose.yml").read_text(encoding="utf-8")
    assert info["id"] == folder.name, f"{folder.name}: the id is the folder's name"
    for key in ("created_at", "updated_at"):
        assert info[key] <= time.time() * 1000, f"{folder.name}: Runtipi hides an app whose {key} is in the future"
    assert info["exposable"] and info["dynamic_config"], folder.name
    assert "arm64" in info["supported_architectures"], f"{folder.name}: the server is arm64"
    images = re.findall(r"^\s*image:\s*(\S+)", compose, re.M)
    for image in images:
        assert re.search(r":v?\d+\.\d+", image), f"{folder.name}: {image} has no fixed version"
        if image.startswith("harrbor/"):
            assert "pull_policy: never" in compose, f"{folder.name}: {image} exists only on the server"
    assert any(info["version"] in i for i in images), f"{folder.name}: version and image differ"
    assert not re.search(r"^\s*ports:", compose, re.M), f"{folder.name}: opens a port"
    names = {f["env_variable"] for f in info["form_fields"]} | {"APP_DATA_DIR"}
    for used in re.findall(r"\$\{(\w+)\}", compose):
        assert used in names, f"{folder.name}: {used} is never set"
    assert (folder / "metadata/logo.jpg").read_bytes()[:2] == b"\xff\xd8", f"{folder.name}: logo must be a JPG"
    assert (folder / "metadata/description.md").exists()
print(f"App store OK: {', '.join(p.name for p in folders)}")
