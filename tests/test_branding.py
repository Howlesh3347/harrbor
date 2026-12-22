#!/usr/bin/env python3
"""The app icon must be the logo chosen in Settings, on Windows and Android."""

import pathlib
import re
import sys

from PIL import Image

ROOT = pathlib.Path(__file__).resolve().parent.parent
MAIN = ROOT / "app/android/app/src/main"
RES = MAIN / "res"
SIZES = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}


def _mean_diff(a, b):
    ba, bb = a.tobytes(), b.tobytes()
    return sum(abs(x - y) for x, y in zip(ba, bb)) / len(ba)


def main() -> int:
    failures = []
    ico = Image.open(ROOT / "app/windows/runner/resources/app_icon.ico")
    ico.size = (256, 256)
    ref = ico.convert("RGBA")
    for density, size in SIZES.items():
        path = RES / f"mipmap-{density}/ic_launcher.png"
        icon = Image.open(path).convert("RGBA") if path.exists() else None
        if icon is None or icon.size != (size, size):
            failures.append(f"{density}: missing or wrong size")
        elif _mean_diff(icon, ref.resize((size, size), Image.LANCZOS)) > 12:
            failures.append(f"{density}: does not match the Windows icon")

    dart = (ROOT / "packages/harrbor_design/lib/src/umbrel_primitives.dart").read_text()
    options = dart[dart.index("options = [") :]
    logos = re.findall(r"\('(\w+)', '", options[: options.index("];")])
    keys = (ROOT / "packages/harrbor_core/lib/src/setting_keys.dart").read_text()
    default = re.search(r"defaultBrandMark = '(\w+)'", keys).group(1)
    manifest = (MAIN / "AndroidManifest.xml").read_text()
    kotlin = next(MAIN.rglob("MainActivity.kt")).read_text()
    if len(logos) < 2:
        failures.append("no logos found in HarrborBrandMark.options")
    for logo in logos:
        for name in (f"drawable/launcher_{logo}.xml", f"drawable-anydpi-v26/launcher_{logo}.xml", f"drawable/launcher_mark_{logo}.xml"):
            if not (RES / name).exists():
                failures.append(f"{logo}: no {name}; run tools/make_icons.py")
        alias = re.search(rf'android:name="\.Logo_{logo}"\s+android:enabled="(\w+)"', manifest)
        if not alias:
            failures.append(f"{logo}: no launcher entry in AndroidManifest.xml")
        elif (alias.group(1) == "true") != (logo == default):
            failures.append(f"{logo}: only the default logo may be enabled")
        if f'"{logo}"' not in kotlin:
            failures.append(f"{logo}: missing from LOGOS in MainActivity.kt")
    if f'DEFAULT_LOGO = "{default}"' not in kotlin:
        failures.append("MainActivity.kt and the app disagree on the default logo")
    for f in failures:
        print("FAIL", f)
    if not failures:
        print(f"Icons match for {len(logos)} logos")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
