"""Harrbor's changes to Wealthfolio: one patch per feature, and never published."""

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
HOME = ROOT / "server/wealthfolio"
core = (HOME / "files/crates/core/src/harrbor/features.rs").read_text(encoding="utf-8")
ids = set(re.findall(r'pub const \w+: &str = "(\w+)";', core))
assert ids, "no features found"

patches = {p.stem for p in (HOME / "patches").glob("*.patch")}
assert "base" in patches
assert patches - {"base"} <= ids, f"unknown features: {patches - {'base'} - ids}"
assert not (HOME / "files/crates/core/src/harrbor/missing.txt").read_text().strip(), (
    "missing.txt is filled in by prepare.sh, never by hand"
)
page = (HOME / "files/apps/frontend/src/pages/settings/harrbor/feature-text.ts").read_text(encoding="utf-8")
for feature in ids:
    assert f"  {feature}: {{" in page, f"{feature} has no name on the settings page"

# Patches only touch existing files; new ones belong in files/.
for patch in (HOME / "patches").glob("*.patch"):
    assert "new file mode" not in patch.read_text(encoding="utf-8"), f"{patch.name} adds a file"

# Wealthfolio's trademark rules: a changed copy is not published under its name.
for path in [*HOME.glob("*.sh"), *(ROOT / ".github/workflows").glob("*.yml")]:
    text = path.read_text(encoding="utf-8")
    if path.name == "photos-worker.yml":  # Harrbor's own program, and only that
        assert "wealthfolio" not in text.lower() and set(re.findall(r"ghcr\.io/[\w/-]+", text)) == {"ghcr.io/howlesh3347/photos-worker"}
        assert set(re.findall(r"context: (\S+)", text)) == {"server/photos-worker"}
        continue
    assert not re.search(r"docker (?:buildx )?push|--push|push: true", text), f"{path.name} publishes an image"
print(f"Wealthfolio features OK: {', '.join(sorted(ids))}")
