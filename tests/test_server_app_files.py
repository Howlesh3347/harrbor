"""The apps we add to Runtipi ourselves: pinned, private and signed in."""

import json
import re
from pathlib import Path

APPS = Path(__file__).resolve().parent.parent / "server/apps"

folders = [p for p in APPS.iterdir() if p.is_dir() and not p.name.startswith("__")]
assert folders, "no apps found"
for folder in folders:
    compose = (folder / "docker-compose.yml").read_text(encoding="utf-8")
    options = json.loads((folder / "install.json").read_text())
    for image in re.findall(r"^\s*image:\s*(\S+)", compose, re.M):
        assert re.search(r":v?\d+\.\d+", image), f"{folder.name}: {image} has no fixed version"
    assert not re.search(r"^\s*ports:", compose, re.M), f"{folder.name}: opens a port"
    if re.search(r"AUTH_REQUIRED:\s*\"?false", compose):
        assert options["protect"] is True, f"{folder.name}: would be open to anyone"
    assert options["address"] == folder.name, f"{folder.name}: the address is the app's own name"
    assert (folder / "logo.jpg").read_bytes()[:2] == b"\xff\xd8", f"{folder.name}: logo must be a JPG"
    assert (folder / "description.md").read_text().startswith("---\nname:")
print(f"Server apps OK: {', '.join(p.name for p in folders)}")
